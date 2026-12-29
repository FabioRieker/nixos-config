// The screensaver's drawing code, used as it is (pkgs/forge-screensaver/src):
// the cell grid, colours, the wallpaper palette, the logos, the terminal
// output and the headless rasteriser. Included by both binaries.
#[path = "../../forge-screensaver/src/art.rs"]
pub mod art;
#[path = "../../forge-screensaver/src/canvas.rs"]
pub mod canvas;
#[path = "../../forge-screensaver/src/font.rs"]
pub mod font;
#[path = "../../forge-screensaver/src/palette.rs"]
pub mod palette;
#[path = "../../forge-screensaver/src/picked.rs"]
pub mod picked;
#[path = "../../forge-screensaver/src/raster.rs"]
pub mod raster;
#[path = "../../forge-screensaver/src/term.rs"]
pub mod term;
#[path = "../../forge-screensaver/src/util.rs"]
pub mod util;
