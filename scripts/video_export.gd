extends Node
## Replay video export (update 78, Jesse: export the replay in whatever camera I picked).
##
## The replay is drawn frame by frame at an exact 1/30 s step, however long each frame takes to
## draw, so the video is smooth even when the phone can't draw that fast live. Each frame goes
## through a small SubViewport whose shader turns the screen picture into the YUV layout the
## phone's video encoder takes (720p, the middle 16:9 of the screen). On Android the frames go
## to the phone's own H.264 encoder (MediaCodec) and into an MP4 (MediaMuxer), which is then
## filed in the gallery under Movies/ATR Motorsport through the media store, like the photos.
## No sound: the game's audio isn't recorded.
##
## Anywhere else (the test machine) the frames are written raw to user://replay_test.yuv, so the
## colour conversion can be checked.

const W := 1280
const H := 720
const RATE := 30
const BITRATE := 10000000

var conv: SubViewport          # the screen picture in, YUV bytes out
var _mat: ShaderMaterial
var layout := 0                # 0 NV12 (colour format 21), 1 I420 (19)
var error := ""
var frames := 0
var path := ""                 # where the finished video is (gallery path on Android)

# Android encoder
var _codec
var _muxer
var _info
var _track := -1
var _muxing := false
var _file := ""
var _done_out := false
# elsewhere
var _raw: FileAccess
# Each frame goes to the encoder through a small file (Jesse, Dec 12: on his phone the frame
# bytes handed straight to the encoder's buffer never arrived, "frame copy 0 of 1382400"):
# the game writes the frame to the file and Java reads it into the buffer itself.
var _stage: FileAccess
var _stage_path := ""
var _raf
var _chan

const CONV := """
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D src : filter_linear, repeat_disable;
uniform vec2 crop_min = vec2(0.0);
uniform vec2 crop_size = vec2(1.0);
uniform int layout = 0;   // 0 NV12, 1 I420
const float W = 1280.0;
const float H = 720.0;
vec3 rgb_at(vec2 px) {
	return texture(src, crop_min + px / vec2(W, H) * crop_size).rgb;
}
float yv(vec3 c) { return (16.0 + 65.481 * c.r + 128.553 * c.g + 24.966 * c.b) / 255.0; }
float uv_(vec3 c) { return (128.0 - 37.797 * c.r - 74.203 * c.g + 112.0 * c.b) / 255.0; }
float vv(vec3 c) { return (128.0 + 112.0 * c.r - 93.786 * c.g - 18.214 * c.b) / 255.0; }
void fragment() {
	// this pixel holds 4 bytes of the frame, in order
	vec2 p = floor(FRAGCOORD.xy);
	vec4 o;
	if (p.y < H) {
		float y = p.y + 0.5;
		o = vec4(yv(rgb_at(vec2(p.x * 4.0 + 0.5, y))), yv(rgb_at(vec2(p.x * 4.0 + 1.5, y))),
			yv(rgb_at(vec2(p.x * 4.0 + 2.5, y))), yv(rgb_at(vec2(p.x * 4.0 + 3.5, y))));
	} else if (layout == 0) {
		// NV12: rows of U V U V for each 2x2 block; the sample sits on the block's middle
		float r = p.y - H;
		float sy = r * 2.0 + 1.0;
		vec3 a = rgb_at(vec2(p.x * 4.0 + 1.0, sy));
		vec3 b = rgb_at(vec2(p.x * 4.0 + 3.0, sy));
		o = vec4(uv_(a), vv(a), uv_(b), vv(b));
	} else {
		// I420: the U plane, then the V plane, each 640 x 360 bytes
		float r = p.y - H;
		bool is_v = r >= H / 4.0;
		float rr = is_v ? r - H / 4.0 : r;
		float b0 = rr * W + p.x * 4.0;
		float vals[4];
		for (int k = 0; k < 4; k++) {
			float b = b0 + float(k);
			float cy = floor(b / 640.0);
			float cx = b - cy * 640.0;
			vec3 c = rgb_at(vec2(cx * 2.0 + 1.0, cy * 2.0 + 1.0));
			vals[k] = is_v ? vv(c) : uv_(c);
		}
		o = vec4(vals[0], vals[1], vals[2], vals[3]);
	}
	COLOR = o;
}
"""


## Make the converter. Call once, then wait a frame before the first grab.
func setup(src: Texture2D, screen: Vector2) -> void:
	conv = SubViewport.new()
	conv.size = Vector2i(W / 4, H * 3 / 2)
	conv.transparent_bg = true   # RGBA8, so each pixel carries 4 bytes (blend_disabled keeps alpha out of the colour)
	conv.disable_3d = true
	conv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(conv)
	var r := ColorRect.new()
	r.size = Vector2(conv.size)
	_mat = ShaderMaterial.new()
	_mat.shader = Shader.new()
	_mat.shader.code = CONV
	_src = src
	_mat.set_shader_parameter("src", src)
	# the middle 16:9 of the screen
	var aspect := screen.x / maxf(screen.y, 1.0)
	var want := float(W) / float(H)
	if aspect > want:
		var k := want / aspect
		_mat.set_shader_parameter("crop_min", Vector2((1.0 - k) * 0.5, 0.0))
		_mat.set_shader_parameter("crop_size", Vector2(k, 1.0))
	else:
		var k := aspect / want
		_mat.set_shader_parameter("crop_min", Vector2(0.0, (1.0 - k) * 0.5))
		_mat.set_shader_parameter("crop_size", Vector2(1.0, k))
	r.material = _mat
	conv.add_child(r)


## Share of the screen width left free on each side of the 16:9 frame (0 on a 16:9 screen).
static func side_margin(screen: Vector2) -> float:
	var aspect := screen.x / maxf(screen.y, 1.0)
	return maxf(0.0, (1.0 - (16.0 / 9.0) / aspect) * 0.5)


## Start the encoder. Returns false (and sets error) when it can't.
func open() -> bool:
	frames = 0
	error = ""
	if OS.get_name() != "Android":
		_raw = FileAccess.open("user://replay_test.yuv", FileAccess.WRITE)
		path = ProjectSettings.globalize_path("user://replay_test.yuv")
		return _raw != null
	var mc := JavaClassWrapper.wrap("android.media.MediaCodec")
	var mf := JavaClassWrapper.wrap("android.media.MediaFormat")
	if mc == null or mf == null:
		error = "no video classes"
		return false
	for lay in [0, 1]:
		_codec = mc.createEncoderByType("video/avc")
		if _codec == null:
			error = "no H.264 encoder " + _exc()
			return false
		var fmt = mf.createVideoFormat("video/avc", W, H)
		fmt.setInteger("color-format", 21 if lay == 0 else 19)
		fmt.setInteger("bitrate", BITRATE)
		fmt.setInteger("frame-rate", RATE)
		fmt.setInteger("i-frame-interval", 1)
		_exc()
		_codec.configure(fmt, null, null, 1)
		var e := _exc()
		if e == "":
			layout = lay
			break
		_codec.release()
		_exc()
		_codec = null
		error = "configure: " + e
	if _codec == null:
		return false
	error = ""
	_mat.set_shader_parameter("layout", layout)
	_codec.start()
	if _fail("start"):
		return false
	var bi := JavaClassWrapper.wrap("android.media.MediaCodec$BufferInfo")
	if bi:
		_info = bi.call("BufferInfo")
		if _info == null:
			_exc()
			_info = bi.call("MediaCodec$BufferInfo")
	if _info == null:
		error = "no buffer info " + _exc()
		_close_codec()
		return false
	_file = OS.get_cache_dir().path_join("atr_replay.mp4")
	if FileAccess.file_exists(_file):
		DirAccess.remove_absolute(_file)
	var mm := JavaClassWrapper.wrap("android.media.MediaMuxer")
	_muxer = mm.MediaMuxer(_file, 0) if mm else null
	if _muxer == null:
		error = "no muxer " + _exc()
		_close_codec()
		return false
	_track = -1
	_muxing = false
	_done_out = false
	_open_stage()
	return true


func _open_stage() -> void:
	_stage_path = OS.get_cache_dir().path_join("atr_frame.yuv")
	_stage = FileAccess.open(_stage_path, FileAccess.WRITE_READ)
	if _stage == null:
		return
	var zeros := PackedByteArray()
	zeros.resize(W * H * 3 / 2)
	_stage.store_buffer(zeros)
	_stage.flush()
	var rc := JavaClassWrapper.wrap("java.io.RandomAccessFile")
	_raf = rc.RandomAccessFile(_stage_path, "r") if rc else null
	_chan = _raf.getChannel() if _raf else null
	if _chan == null:
		_exc()
		_close_stage()


func _close_stage() -> void:
	if _chan:
		_chan.close()
		_exc()
	if _raf:
		_raf.close()
		_exc()
	_chan = null
	_raf = null
	if _stage:
		_stage.close()
		_stage = null
		DirAccess.remove_absolute(_stage_path)


## Fill the encoder's buffer from the staged frame file. Returns the bytes that went in.
func _fill_from_stage(buf, yuv: PackedByteArray) -> int:
	_stage.seek(0)
	_stage.store_buffer(yuv)
	_stage.flush()
	_chan.position(0)
	_exc()
	var got := 0
	for k in 32:
		var n := int(_chan.read(buf))
		if _exc() != "" or n <= 0:
			break
		got += n
		if got >= yuv.size():
			break
	return got


## The YUV bytes of the frame the converter drew last. A frame that came back empty (the
## converter skipped a draw: all zeros, which a video player shows as flat green, Jesse's
## Dec 12 export) is replaced by the last good one, and the converter is woken up again.
var blank := 0                 # frames that came back empty
var _last := PackedByteArray()
var _src: Texture2D
var _run := 0                  # empty frames in a row
var _copy: ImageTexture        # set once the converter can't read the screen directly


func grab() -> PackedByteArray:
	if _copy == null and OS.get_environment("APEX_VIDEOCOPY") != "":   # test the fallback
		_run = 3
		_wake()
	if _copy:
		_feed_copy()
	var img := conv.get_texture().get_image()
	var d := img.get_data() if img else PackedByteArray()
	if d.size() != W * H * 3 / 2 or _looks_blank(d):
		blank += 1
		_run += 1
		_wake()
		if not _last.is_empty():
			return _last
		if d.size() != W * H * 3 / 2:
			d.resize(W * H * 3 / 2)
		return d
	_run = 0
	_last = d
	return d


## Real video has Y (brightness) bytes of 16 and up everywhere; an empty frame is all zeros.
static func _looks_blank(d: PackedByteArray) -> bool:
	var zeros := 0
	for k in 64:
		var i := (k * 104729 + 331) % (W * H)
		if d[i] == 0:
			zeros += 1
	return zeros >= 60


## Hand the converter the screen again and have it draw. After three empty frames in a row
## it gets a copy of the screen picture each frame instead of reading the screen itself.
func _wake() -> void:
	var vp := get_viewport()
	if _run >= 3 and _copy == null and vp:
		var shot := vp.get_texture().get_image()
		if shot and not shot.is_empty():
			_copy = ImageTexture.create_from_image(shot)
			_src = _copy
			print("VIDEO converter now copies the screen")
	elif vp and _copy == null:
		_src = vp.get_texture()
	if _mat and _src:
		_mat.set_shader_parameter("src", _src)
	conv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for r in conv.get_children():
		(r as CanvasItem).queue_redraw()


func _feed_copy() -> void:
	var shot := get_viewport().get_texture().get_image()
	if shot == null or shot.is_empty():
		return
	if Vector2i(shot.get_size()) == Vector2i(_copy.get_size()):
		_copy.update(shot)
	else:
		_copy.set_image(shot)


## Hand one frame to the encoder. Returns false on a failure (error says what).
func push(yuv: PackedByteArray) -> bool:
	if _raw:
		_raw.store_buffer(yuv)
		frames += 1
		return true
	var idx := -1
	for tries in 50:
		idx = int(_codec.dequeueInputBuffer(10000))
		if idx >= 0:
			break
		_drain(false)
	if idx < 0:
		error = "encoder busy " + _exc()
		return false
	var buf = _codec.getInputBuffer(idx)
	if buf == null:
		error = "no input buffer " + _exc()
		return false
	buf.clear()
	var got := 0
	if _chan:
		got = _fill_from_stage(buf, yuv)
	if got != yuv.size():
		# no file route (or it fell short): hand the bytes over directly
		buf.clear()
		buf.put(yuv)
		if _fail("put"):
			return false
		got = int(buf.position())
	# the whole frame has to have gone in; a short copy plays back as a flat green picture
	if got != yuv.size():
		error = "frame copy %d of %d bytes%s" % [got, yuv.size(), "" if _chan else " (no file route)"]
		return false
	_codec.queueInputBuffer(idx, 0, yuv.size(), frames * 1000000 / RATE, 0)
	if _fail("queue"):
		return false
	frames += 1
	_drain(false)
	return error == ""


## Finish the file. Returns the gallery path, or "" on a failure.
func finish() -> String:
	if _raw:
		_raw.close()
		_raw = null
		return path
	if _codec == null:
		return ""
	var idx := -1
	for tries in 100:
		idx = int(_codec.dequeueInputBuffer(10000))
		if idx >= 0:
			break
		_drain(false)
	if idx >= 0:
		_codec.queueInputBuffer(idx, 0, 0, frames * 1000000 / RATE, 4)   # end of stream
		_exc()
	_drain(true)
	if _muxing:
		_muxer.stop()
		_fail("muxer stop")
	_muxer.release()
	_exc()
	_close_codec()
	if error != "" or not _muxing:
		if error == "":
			error = "no video came out"
		return ""
	var bytes := FileAccess.get_file_as_bytes(_file)
	DirAccess.remove_absolute(_file)
	if bytes.is_empty():
		error = "empty video file"
		return ""
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	var name := "ATR_%s.mp4" % stamp
	var e := _to_gallery(bytes, name)
	if e != "":
		error = e
		return ""
	path = "Movies/ATR Motorsport".path_join(name)
	return path


func cancel() -> void:
	if _raw:
		_raw.close()
		_raw = null
		return
	if _muxer:
		if _muxing:
			_muxer.stop()
		_muxer.release()
		_exc()
	_close_codec()
	if _file != "" and FileAccess.file_exists(_file):
		DirAccess.remove_absolute(_file)


## Move what the encoder has finished into the file. At the end, keep going until the
## end-of-stream buffer (an empty one) comes out.
func _drain(to_end: bool) -> void:
	var idle := 0
	while true:
		var out := int(_codec.dequeueOutputBuffer(_info, 10000 if to_end else 0))
		if out == -1:   # nothing ready
			if not to_end or _done_out:
				return
			idle += 1
			if idle > 300:
				error = "the encoder never finished"
				return
			continue
		if out == -2:   # the format is known: the muxer can start
			if not _muxing:
				_track = int(_muxer.addTrack(_codec.getOutputFormat()))
				_muxer.start()
				_muxing = not _fail("muxer start")
			continue
		if out < 0:     # buffers changed (old phones): nothing to do
			continue
		var ob = _codec.getOutputBuffer(out)
		var size := int(ob.remaining()) if ob else 0
		if size == 0:
			_codec.releaseOutputBuffer(out, false)
			_exc()
			if to_end:
				_done_out = true
				return
			continue
		# the encoder's set-up data (SPS and PPS, NAL type 7 after the start code) is already in
		# the format the muxer got, and must not be written as a frame
		var p0 := int(ob.position())
		var nal := int(ob.get(p0 + 4)) & 0x1F
		if int(ob.position()) != p0:   # the peek must not move where the frame starts
			ob.position(p0)
		if not (size < 256 and nal == 7) and _muxing:
			_muxer.writeSampleData(_track, ob, _info)
			_fail("write")
		_codec.releaseOutputBuffer(out, false)
		_exc()
		if error != "":
			return


func _close_codec() -> void:
	_close_stage()
	if _codec:
		_codec.stop()
		_exc()
		_codec.release()
		_exc()
		_codec = null


func _to_gallery(bytes: PackedByteArray, name: String) -> String:
	if not Engine.has_singleton("AndroidRuntime"):
		return "no AndroidRuntime"
	var act = Engine.get_singleton("AndroidRuntime").getActivity()
	var resolver = act.getContentResolver() if act else null
	if resolver == null:
		return "no resolver " + _exc()
	var uri_c := JavaClassWrapper.wrap("android.net.Uri")
	var cv_c := JavaClassWrapper.wrap("android.content.ContentValues")
	var coll = uri_c.parse("content://media/external/video/media")
	var cv = cv_c.ContentValues()
	cv.put("_display_name", name)
	cv.put("mime_type", "video/mp4")
	cv.put("relative_path", "Movies/ATR Motorsport")
	var uri = resolver.insert(coll, cv)
	if uri == null:
		return "insert failed " + _exc()
	var os = resolver.openOutputStream(uri)
	if os == null:
		return "no stream " + _exc()
	os.write(bytes)
	os.flush()
	os.close()
	var e := _exc()
	return "" if e == "" else "gallery write: " + e


func _fail(step: String) -> bool:
	var e := _exc()
	if e != "":
		error = step + ": " + e
		return true
	return false


static func _exc() -> String:
	if not ClassDB.class_exists("JavaClassWrapper") or OS.get_name() != "Android":
		return ""
	var e = JavaClassWrapper.get_exception()
	return str(e.toString()) if e else ""
