class_name Icons
extends RefCounted
## The line icons of the menus, drawn here as vectors and turned into textures when first used.
const SHAPES := {
	"back": "<path d='M14.5 5 7.5 12l7 7'/>",
	"next": "<path d='M9.5 5l7 7-7 7'/>",
	"globe": "<circle cx='12' cy='12' r='9'/><ellipse cx='12' cy='12' rx='4' ry='9'/><path d='M3.4 12h17.2'/>",
	"wifi": "<path d='M3 9.8a13 13 0 0 1 18 0M6.4 13.6a8 8 0 0 1 11.2 0'/><circle cx='12' cy='18' r='1.7' fill='#fff'/>",
	"person": "<circle cx='12' cy='7.8' r='4'/><path d='M4.5 20.5c.6-4.3 3.6-6.3 7.5-6.3s6.9 2 7.5 6.3'/>",
	"people": "<circle cx='9' cy='8' r='3.4'/><path d='M2.8 19.5c.5-3.7 2.9-5.6 6.2-5.6s5.7 1.9 6.2 5.6M15.4 4.9a3.4 3.4 0 0 1 0 6.2M17.6 14.4c2 .8 3.3 2.5 3.6 5.1'/>",
	"sliders": "<path d='M3.5 7.5h17M3.5 16.5h17'/><circle cx='9' cy='7.5' r='2.6' fill='#fff'/><circle cx='15.5' cy='16.5' r='2.6' fill='#fff'/>",
	"help": "<path d='M8.2 8.8a3.9 3.9 0 1 1 5.6 3.5c-1.2.6-1.8 1.4-1.8 2.7'/><circle cx='12' cy='19' r='1.2' fill='#fff'/>",
	"play": "<path d='M7.5 5v14l11-7z' fill='#fff'/>",
	"dice": "<rect x='4' y='4' width='16' height='16' rx='4'/><g fill='#fff' stroke-width='1'><circle cx='8.6' cy='8.6' r='1'/><circle cx='15.4' cy='15.4' r='1'/><circle cx='12' cy='12' r='1'/></g>",
	"check": "<path d='M5 12.8l4.6 4.6L19.4 7.2'/>",
	"plus": "<path d='M12 5.5v13M5.5 12h13'/>",
	"minus": "<path d='M5.5 12h13'/>",
	"lock": "<rect x='5' y='10.500' width='14' height='10' rx='2.500' fill='#fff'/><path d='M8 10.500V7.800a4 4 0 0 1 8 0v2.700'/>",
	"edit": "<path d='M4.500 19.500l1-4.600L16.300 4.100a2 2 0 0 1 2.800 0l.800.800a2 2 0 0 1 0 2.800L9.100 18.500zM14 6.400l3.600 3.600'/>",
	"exit": "<path d='M13.5 4H6.5a1.5 1.5 0 0 0-1.5 1.5v13A1.5 1.5 0 0 0 6.5 20h7M10.5 12h10M17 8.2l3.8 3.8-3.8 3.8'/>",
	"again": "<path d='M19.6 12a7.6 7.6 0 1 1-2.4-5.5M19.6 3.6v4.2h-4.2'/>",
	"pause": "<path d='M8.5 5.5v13M15.5 5.5v13' stroke-width='3.4'/>",
	"crown": "<path d='M4 8.2l4.2 3.6L12 5.6l3.8 6.2L20 8.2 18.4 18H5.6z' fill='#fff'/>",
	"bot": "<rect x='4.5' y='8.5' width='15' height='11' rx='3.5'/><path d='M12 8.5V5'/><g fill='#fff'><circle cx='12' cy='4' r='.8'/><circle cx='9' cy='13.6' r='.8'/><circle cx='15' cy='13.6' r='.8'/></g>",
	"full": "<path d='M4 9V5.5A1.5 1.5 0 0 1 5.5 4H9M15 4h3.5A1.5 1.5 0 0 1 20 5.5V9M20 15v3.5a1.5 1.5 0 0 1-1.5 1.5H15M9 20H5.5A1.5 1.5 0 0 1 4 18.5V15'/>",
	"dot": "<circle cx='12' cy='12' r='9' fill='#fff' stroke='none'/>",
	# The buttons of a match: solid shapes, to be read at a glance.
	"punch": "<g fill='#fff' stroke='none'><rect x='3.6' y='4.6' width='3.7' height='8.4' rx='1.8'/><rect x='8' y='3.6' width='3.7' height='9.4' rx='1.8'/><rect x='12.4' y='3.9' width='3.7' height='9.1' rx='1.8'/><rect x='16.8' y='5' width='3.6' height='8' rx='1.8'/><rect x='3.6' y='13.8' width='11.6' height='3.7' rx='1.85'/><path d='M16.1 13.8h4.3v2.4c0 2.3-1.2 3.6-2.3 4.9H7.6c-1-.8-1.8-1.7-2.4-2.8h8.3c1.5 0 2.6-1.2 2.6-2.7z'/></g>",
	"kick": "<path d='M9 2.8h5.6v7.4c0 1.3.8 2 2 2.4l2.9.9c1.5.5 2.3 1.7 2.3 3.2v.9H9z' fill='#fff' stroke='none'/><rect x='9' y='18.6' width='12.8' height='2.4' rx='1.2' fill='#fff' stroke='none'/><path d='M2.6 6.4h3.2M1.8 11.6h4M2.6 16.8h3.2' stroke-width='2'/>",
	"grab": "<path d='M8.3 11.5V6M11.5 11V3.9M14.7 11V4.7M17.9 12.5V7.3' stroke-width='2.7'/><path d='M6.95 10.6h12.3v4.2c0 3.8-2.4 6.4-6 6.4-2.7 0-4.3-1.2-5.7-3.5L4 12.4c-.8-1.5 1.1-2.8 2.3-1.5l.7.8z' fill='#fff' stroke='none'/>",
	"dodge": "<path d='M12.6 5l7 7-7 7M4.6 5l7 7-7 7' stroke-width='3'/>",
	"run": "<circle cx='15.6' cy='4.4' r='2.5' fill='#fff' stroke='none'/><path d='M13 8.4l-3.300 5.200 4 2.400-1.600 5.400M9.900 13.400l-1.700 3.600-4.400.300M8 9.300l5-1.100 2.600 3.600 3.600.500' stroke-width='2.700'/><path d='M2 6.200h4.200M1.800 10.600h2.700' stroke-width='1.900'/>",
	"jump": "<path d='M12 16.4V4.6M6 10.2l6-6 6 6M5.5 20.8h13' stroke-width='3'/>",
	"throw": "<circle cx='5.8' cy='17.6' r='3.3' fill='#fff' stroke='none'/><path d='M7.6 10.8c2.2-4.2 6.7-5.6 11.6-4M15.2 2.7l4.6 4.3-5.2 3.5' stroke-width='2.8'/>",
	"drop": "<path d='M12 3.4v10.8M6.6 9.4l5.4 5.4 5.4-5.4M4.6 20.4h14.8' stroke-width='2.8'/>",
	"smash": "<g fill='#fff' stroke='none' transform='rotate(40 12 12)'><rect x='5.2' y='1.6' width='13.6' height='7.6' rx='1.9'/><rect x='10.4' y='10' width='3.2' height='13' rx='1.6'/></g>",
	"use": "<path d='M13.6 1.8 4.6 13.4h6L9.4 22.2l9.6-12h-6.2z' fill='#fff' stroke-width='1'/>",
	"fire": "<circle cx='12' cy='12' r='6.6' stroke-width='2.4'/><path d='M12 1.9v5M12 17.1v5M1.9 12h5M17.1 12h5' stroke-width='2.4'/><circle cx='12' cy='12' r='1.7' fill='#fff' stroke='none'/>",
	"heal": "<path fill-rule='evenodd' d='M12 21.2C5.4 16.8 2.2 13 2.2 8.8 2.2 5.700 4.500 3.400 7.400 3.400c1.900 0 3.500.900 4.600 2.500 1.100-1.600 2.700-2.500 4.600-2.500 2.900 0 5.200 2.300 5.200 5.400 0 4.200-3.200 8-9.800 12.400zM10.700 8v2.700H8v2.600h2.700V16h2.600v-2.700H16v-2.600h-2.700V8z' fill='#fff' stroke='none'/>",
}
static var _made := {}

static func line(n: String) -> String:
	return "<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24' fill='none' stroke='#fff' stroke-width='2.3' stroke-linecap='round' stroke-linejoin='round'>%s</svg>" % SHAPES[n]

static func tex(n: String) -> Texture2D:
	return svg(n, line(n), 4.0)

static func image(code: String, scale: float) -> Image:
	var im := Image.new()
	if im.load_svg_from_string(code, scale) != OK: push_error("bad picture: " + code); im = Image.create(96, 96, false, Image.FORMAT_RGBA8)
	im.fix_alpha_edges()
	return im

## Any other vector picture, made once and kept under the name `n`.
static func svg(n: String, code: String, scale: float) -> Texture2D:
	if not _made.has(n):
		var im := image(code, scale)
		im.generate_mipmaps()
		_made[n] = ImageTexture.create_from_image(im)
	return _made[n]
