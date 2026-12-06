// The moving map's styles (docs/feature-specs/nav-unit.md "Styling"): the renderer (map.vue) takes every colour,
// width and font from one of these, never its own. Day: a light, paper-chart look; Night: dark and dim. Custom styles
// later (#8) are more objects of this shape.
export const MAP_STYLES = {
  day: {
    background: "#f2eddc",
    rings: { color: "rgba(40, 50, 70, 0.45)", width: 1, dash: [4, 4], label: "rgba(40, 50, 70, 0.8)" },
    runway: { color: "#2b3445", width: 3 },
    // airport symbols by kind letter (map.lua): L large, M medium, S small, W seaplane base, H heliport
    airport: {
      L: { fill: "#1f5fbf", stroke: "#0d2f66", r: 5.5 },
      M: { fill: "#1f5fbf", stroke: "#0d2f66", r: 4.5 },
      S: { fill: "#f2eddc", stroke: "#a8166e", r: 3.5 },
      W: { fill: "#f2eddc", stroke: "#1f5fbf", r: 3.5 },
      H: { fill: "#f2eddc", stroke: "#a8166e", r: 3 },
    },
    label: { color: "#1c2330", halo: "rgba(242, 237, 220, 0.9)", haloWidth: 3, font: "bold 11px sans-serif" },
    dto: { color: "#b0008a", width: 2 },
    route: { color: "#1c2330", width: 2, wpt: "#1c2330" },
    plane: { fill: "#1c2330", stroke: "#f2eddc" },
    text: { color: "#1c2330", halo: "rgba(242, 237, 220, 0.9)", font: "bold 12px sans-serif" },
    north: "#a8166e",
    // the ground (mapBase.js): a canvas filter per base map, applied once per tile; dim: a wash over the base map
    base: { map: { filter: "" }, sat: { filter: "" }, dim: "rgba(242, 237, 220, 0.15)" },
    terrain: { red: "rgba(214, 40, 40, 0.6)", yellow: "rgba(226, 180, 0, 0.5)" },
    track: { color: "#007a8a", width: 2, dash: [8, 5] },
    status: { font: "bold 11px sans-serif" },   // the ground layers' status lines (map.vue groundStatus)
    credit: { font: "10px sans-serif", color: "rgba(255, 255, 255, 0.75)", background: "rgba(0, 0, 0, 0.5)" },
  },
  night: {
    background: "#0a0e13",
    rings: { color: "rgba(170, 185, 205, 0.35)", width: 1, dash: [4, 4], label: "rgba(170, 185, 205, 0.7)" },
    runway: { color: "#c9d1dc", width: 3 },
    airport: {
      L: { fill: "#3d8fe0", stroke: "#9cc8f5", r: 5.5 },
      M: { fill: "#3d8fe0", stroke: "#9cc8f5", r: 4.5 },
      S: { fill: "#0a0e13", stroke: "#d65aa8", r: 3.5 },
      W: { fill: "#0a0e13", stroke: "#3d8fe0", r: 3.5 },
      H: { fill: "#0a0e13", stroke: "#d65aa8", r: 3 },
    },
    label: { color: "#c9d1dc", halo: "rgba(10, 14, 19, 0.9)", haloWidth: 3, font: "bold 11px sans-serif" },
    dto: { color: "#e040fb", width: 2 },
    route: { color: "#e6ebf1", width: 2, wpt: "#e6ebf1" },
    plane: { fill: "#ffffff", stroke: "#0a0e13" },
    text: { color: "#dfe5ec", halo: "rgba(10, 14, 19, 0.9)", font: "bold 12px sans-serif" },
    north: "#d65aa8",
    base: { map: { filter: "invert(1) hue-rotate(180deg) brightness(0.75) contrast(0.9)" }, sat: { filter: "brightness(0.6)" },
      dim: "rgba(10, 14, 19, 0.2)" },
    terrain: { red: "rgba(230, 30, 30, 0.55)", yellow: "rgba(230, 200, 0, 0.45)" },
    track: { color: "#22d3ee", width: 2, dash: [8, 5] },
    status: { font: "bold 11px sans-serif" },   // the ground layers' status lines (map.vue groundStatus)
    credit: { font: "10px sans-serif", color: "rgba(255, 255, 255, 0.75)", background: "rgba(0, 0, 0, 0.5)" },
  },
}
