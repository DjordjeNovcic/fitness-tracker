// Pravi icons.js: Phosphor ikonice (MIT, @phosphor-icons/core) koje aplikacija
// koristi, kao gotovi SVG sadržaj. Jedan stil kroz celu aplikaciju, kao SF
// Symbols na iOS-u: obična (regular), deblja (bold, mala dugmad) i popunjena
// (fill: aktivan tab i metrike u obojenim pločicama, kao Zdravlje na iPhone-u).
//
//   node scripts/build-icons.mjs
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const assets = join(process.cwd(), "node_modules/@phosphor-icons/core/assets");

// naziv u aplikaciji → naziv u Phosphor-u
export const ICON_NAMES = {
  // navigacija
  plan: "fork-knife",
  foods: "bowl-food",
  recipes: "book-open-text",
  nutrition: "file-text",
  training: "barbell",
  running: "sneaker-move",
  routine: "list-checks",
  progress: "chart-line-up",
  goals: "target",
  groups: "users-three",
  trophy: "trophy",
  settings: "gear-six",
  profile: "user-circle",
  more: "dots-three-circle",
  // dnevne metrike
  water: "drop",
  coffee: "coffee",
  steps: "footprints",
  sleep: "moon-stars",
  burn: "fire",
  weight: "scales",
  summary: "chart-bar",
  heart: "heart",
  bell: "bell-simple",
  // radnje
  add: "plus",
  edit: "pencil-simple",
  delete: "trash",
  save: "floppy-disk",
  copy: "copy",
  open: "arrow-square-out",
  go: "arrow-right",
  tag: "tag",
  swap: "arrows-left-right",
  undo: "arrow-counter-clockwise",
  refresh: "arrows-clockwise",
  signout: "sign-out",
  apply: "check",
  check: "check",
  share: "export",
  close: "x",
  minus: "minus",
  up: "caret-up",
  down: "caret-down",
  "chevron-right": "caret-right",
  "chevron-left": "caret-left",
  flash: "lightning",
  info: "info",
  timer: "timer",
  star: "star",
  search: "magnifying-glass",
  "arrow-up": "arrow-up",
  "arrow-down": "arrow-down",
  eye: "eye",
  "eye-off": "eye-slash",
  sun: "sun",
  moon: "moon",
  menu: "list",
  dots: "dots-three",
  lock: "lock-simple",
  unlock: "lock-simple-open",
  camera: "camera",
  barcode: "barcode",
  calendar: "calendar-blank",
  sparkle: "sparkle",
  wind: "wind",
  clock: "clock-counter-clockwise",
  grid: "squares-four",
  "speaker-on": "speaker-high",
  "speaker-off": "speaker-slash",
  distance: "path",
  pace: "gauge",
};

const NAV = ["plan", "foods", "recipes", "nutrition", "training", "running", "routine", "progress", "goals", "groups", "settings", "more"];
// regular = navigacija i veće ikonice; bold = dugmad i sitni znaci (18px i
// manje, gde bi tanka linija nestala); fill = aktivan tab i metrike.
const VARIANTS = {
  regular: [...NAV, "sun", "moon", "eye", "eye-off", "menu", "bell", "lock", "unlock", "camera", "barcode", "calendar", "wind", "sparkle", "close", "search", "dots", "speaker-on", "speaker-off", "profile"],
  bold: ["add", "edit", "delete", "save", "copy", "open", "go", "tag", "swap", "undo", "refresh", "signout", "apply", "check", "share", "close", "minus", "up", "down", "chevron-right", "chevron-left", "flash", "info", "timer", "star", "search", "arrow-up", "arrow-down", "dots", "heart", "lock", "unlock", "clock", "grid", "barcode", "distance", "pace", "running", "trophy"],
  fill: [...NAV, "water", "coffee", "steps", "sleep", "burn", "weight", "summary", "heart", "bell", "timer", "wind", "star", "lock", "sparkle"],
};

const inner = (variant, phosphorName) => {
  const file = variant === "regular" ? `${phosphorName}.svg` : `${phosphorName}-${variant}.svg`;
  const svg = readFileSync(join(assets, variant, file), "utf8");
  return svg.replace(/^[\s\S]*?<svg[^>]*>/, "").replace(/<\/svg>\s*$/, "").replace(/\s+/g, " ").trim();
};

const out = {};
for (const [variant, names] of Object.entries(VARIANTS)) {
  out[variant] = {};
  for (const name of names) out[variant][name] = inner(variant, ICON_NAMES[name]);
}

writeFileSync(
  "icons.js",
  `// Generisano: node scripts/build-icons.mjs — ne menjati ručno.\n// Phosphor Icons (MIT License, Copyright (c) 2023 Phosphor Icons), viewBox 0 0 256 256.\nexport const PHOSPHOR = ${JSON.stringify(out, null, 0)};\n`
);
console.log(Object.entries(out).map(([variant, set]) => `${variant}: ${Object.keys(set).length}`).join(", "));
