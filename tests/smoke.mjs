// Smoke test celog app-a u pravom pregledaču (Playwright + Chromium), bez
// pravog Firebase-a: tests/stubs/ glumi prijavu i Firestore u memoriji.
//
//   node tests/smoke.mjs [folder]        # podrazumevano: koren repoa
//   node tests/smoke.mjs _site           # sabijena verzija za Pages
//
// Proverava:
//  - svaki tab u svetloj i tamnoj temi, na 390, 360 i 1280px (i 768px u
//    svetloj): bez JS grešaka,
//    bez vodoravnog skrola, ekran nije prazan;
//  - novi nalog: uvod u tri koraka → Danas;
//  - odjavljen korisnik: ekran za prijavu;
//  - glavne radnje: dodavanje namirnice, tajmer odmora, mapa tela, otvorena
//    forma preživi čuvanje u pozadini;
//  - pristupačnost (axe-core, WCAG 2 A/AA) na 390px u obe teme, ako je
//    axe-core instaliran (u CI jeste; lokalno može AXE_CORE=putanja/axe.min.js).
// Izlazi sa kodom 1 ako bilo šta ne prođe, pa zaustavlja deploy.
import { createRequire } from "node:module";
import { createServer } from "node:http";
import { readFile, stat } from "node:fs/promises";
import { extname, join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
// require (ne import) da bi radio i sa globalno instaliranim Playwright-om.
const require = createRequire(import.meta.url);
const { chromium } = require("playwright");
let axeSource = null;
try {
  axeSource = await readFile(process.env.AXE_CORE || require.resolve("axe-core/axe.min.js"), "utf8");
} catch {
  console.log("  (axe-core nije instaliran: provera pristupačnosti se preskače)");
}
const root = resolve(process.argv[2] || join(here, ".."));
const stubs = join(here, "stubs");
const TABS = ["plan", "recipes", "foods", "training", "running", "routine", "progress", "goals"];
const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json",
  ".webmanifest": "application/manifest+json",
  ".svg": "image/svg+xml",
  ".png": "image/png",
};

const server = createServer(async (req, res) => {
  try {
    let path = decodeURIComponent(new URL(req.url, "http://x").pathname);
    if (path.endsWith("/")) path += "index.html";
    const file = join(root, path);
    if (!file.startsWith(root)) throw new Error("outside root");
    await stat(file);
    res.writeHead(200, { "content-type": TYPES[extname(file)] || "application/octet-stream" });
    res.end(await readFile(file));
  } catch {
    res.writeHead(404);
    res.end("not found");
  }
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const base = `http://127.0.0.1:${server.address().port}/`;

const failures = [];
const fail = (where, what) => {
  failures.push(`${where}: ${what}`);
  console.log(`  ✗ ${where}: ${what}`);
};

const browser = await chromium.launch();

async function openPage({ width = 390, theme = "light", mode = "demo" } = {}) {
  const context = await browser.newContext({ viewport: { width, height: 844 }, colorScheme: theme, serviceWorkers: "block", hasTouch: true });
  await context.route(/gstatic\.com\/firebasejs\/.*\/(firebase-[a-z]+\.js)/, async (route) => {
    const name = route.request().url().match(/(firebase-[a-z]+\.js)/)[1];
    route.fulfill({ contentType: "application/javascript", body: await readFile(join(stubs, name)) });
  });
  await context.route(/fonts\.(googleapis|gstatic)\.com/, (route) => route.abort());
  await context.addInitScript(
    ({ theme, mode }) => {
      window.__ftExposeCalc = true;
      try {
        if (!sessionStorage.getItem("smoke-init")) {
          sessionStorage.setItem("smoke-init", "1");
          localStorage.setItem("ft-theme", theme);
          localStorage.setItem("stub-mode", mode);
        }
      } catch {}
    },
    { theme, mode }
  );
  const page = await context.newPage();
  const errors = [];
  page.on("pageerror", (error) => errors.push(error.message));
  return { page, errors, close: () => context.close() };
}

async function checkTabs(width, theme, mode) {
  const label = `${mode} ${theme} ${width}px`;
  const { page, errors, close } = await openPage({ width, theme, mode });
  await page.goto(`${base}#plan`);
  await page.waitForTimeout(1500);
  if (mode === "new") {
    await finishOnboarding(page, label);
  }
  const withAxe = axeSource && width === 390 && mode === "demo";
  if (withAxe) await page.addScriptTag({ content: axeSource });
  for (const tab of TABS) {
    await page.evaluate((t) => (location.hash = t), tab);
    await page.waitForTimeout(450);
    const state = await page.evaluate(() => ({
      overflow: document.documentElement.scrollWidth - document.documentElement.clientWidth,
      height: document.querySelector("main")?.getBoundingClientRect().height || 0,
      // Kod vežbe sme da se vidi samo jedna doza (kratka ili puna).
      doubleDose: [...document.querySelectorAll(".training-exercise-detail")].filter(
        (detail) => [...detail.children].filter((child) => getComputedStyle(child).display !== "none").length > 1
      ).length,
      // Broj u polju sa jedinicom („30 god.“) ne sme da se seče.
      clippedUnits: [...document.querySelectorAll(".input-unit input")].filter(
        (input) => input.offsetParent && input.value && input.scrollWidth > input.clientWidth + 1
      ).map((input) => input.id),
      // Padajuće liste i datumi moraju da imaju strelicu/kalendar u obe teme.
      bareInputs: [...document.querySelectorAll(".field select, .field input[type='date']")].filter(
        (input) => input.offsetParent && getComputedStyle(input).backgroundImage === "none"
      ).length,
    }));
    if (state.overflow > 1) fail(`${label} #${tab}`, `vodoravni skrol ${state.overflow}px`);
    if (state.height < 150) fail(`${label} #${tab}`, `ekran skoro prazan (${Math.round(state.height)}px)`);
    if (state.clippedUnits.length) fail(`${label} #${tab}`, `isečen broj u poljima ${state.clippedUnits.join(", ")}`);
    if (state.bareInputs) fail(`${label} #${tab}`, `${state.bareInputs} polja (izbor/datum) bez ikonice`);
    if (state.doubleDose) fail(`${label} #${tab}`, `${state.doubleDose} vežbi prikazuje dve doze`);
    if (withAxe) {
      const violations = await page.evaluate(async () => {
        const result = await window.axe.run(document, { runOnly: ["wcag2a", "wcag2aa"], resultTypes: ["violations"] });
        return result.violations
          .filter((v) => v.impact === "critical" || v.impact === "serious")
          .map((v) => `${v.id}: ${v.nodes.slice(0, 3).map((n) => n.target.join(" ")).join(", ")}`);
      });
      violations.forEach((v) => fail(`${label} #${tab}`, `pristupačnost ${v}`));
    }
  }
  errors.forEach((message) => fail(label, `JS greška: ${message}`));
  await close();
  console.log(`  ✓ ${label}`);
}

async function finishOnboarding(page, label) {
  if (!(await page.$(".onboarding-card"))) {
    fail(label, "nema uvoda za nov nalog");
    return;
  }
  await page.click('[data-sex="male"]');
  await page.fill("#ob-age", "32");
  await page.fill("#ob-height", "180");
  await page.fill("#ob-weight", "82");
  for (let step = 0; step < 3; step += 1) {
    await page.click(".onboarding-cta");
    await page.waitForTimeout(300);
  }
  if (await page.$(".onboarding-card")) fail(label, "uvod se nije završio");
}

async function checkActions() {
  const { page, errors, close } = await openPage();
  await page.goto(`${base}#plan`);
  await page.waitForTimeout(1500);

  // Dodavanje namirnice u obrok.
  const before = await page.$$eval(".plan-meals-section .meal-entry", (rows) => rows.length);
  await page.click(".meal-card [data-action='start-add-to-meal']");
  await page.waitForTimeout(500);
  // Forma za dodavanje ne sme da viri iz kartice obroka (levo ni desno).
  const sticking = await page.evaluate(() => {
    const form = document.querySelector(".plan-meals-section .meal-composer");
    const card = form && form.closest(".meal-card");
    if (!card) return "nema forme";
    const box = card.getBoundingClientRect();
    const bad = [...card.querySelectorAll("*")].find((el) => {
      const r = el.getBoundingClientRect();
      return r.width > 30 && (r.left < box.left - 1 || r.right > box.right + 1);
    });
    return bad ? `${bad.tagName.toLowerCase()}.${String(bad.className).split(" ")[0]}` : "";
  });
  if (sticking) fail("Danas", `forma za dodavanje izlazi iz kartice obroka: ${sticking}`);
  await page.fill("#food-search-input", "banana");
  await page.waitForTimeout(400);
  // Tačan naziv app izabere sam (čip), inače se bira prvi predlog.
  const suggestion = await page.$(".food-suggest-item");
  if (suggestion) {
    await suggestion.click();
    await page.waitForTimeout(300);
  }
  if (await page.$(".food-match-chip")) {
    await page.click(".meal-composer-submit");
    await page.waitForTimeout(500);
    const after = await page.$$eval(".plan-meals-section .meal-entry", (rows) => rows.length);
    if (after !== before + 1) fail("Danas", `dodavanje namirnice: ${before} → ${after}`);
  } else {
    fail("Danas", "pretraga „banana“ ne nalazi namirnicu");
  }

  // Brzi unos: padeži se prepoznaju, a nepoznata namirnica ne postaje neka
  // slična po prvim slovima („kinoe“ nije Kineska mešavina).
  await page.evaluate(() => window.scrollTo(0, 0));
  await page.click("button:has-text('Brzi unos')");
  await page.waitForTimeout(400);
  await page.fill("textarea", "150 pirinča, 50 sira, 150 spanaća, 100 g kinoe");
  await page.waitForTimeout(700);
  const picked = await page.$$eval("[data-action='set-quick-entry-food']", (selects) =>
    selects.map((select) => select.options[select.selectedIndex]?.text || "")
  );
  const expected = ["Beli pirinac", "Ella sir", "Spanać"];
  if (picked.join("|") !== expected.join("|")) fail("Brzi unos", `prepoznato ${JSON.stringify(picked)}, očekivano ${JSON.stringify(expected)}`);
  await page.keyboard.press("Escape");
  await page.waitForTimeout(300);

  // Danas: skrol ne sme da menja visinu bloka sa danima — ranije se naslov
  // skupljao na pragu od 28px, sadržaj je skakao i treptao pri sporom skrolu.
  const heroHeights = [];
  for (const y of [0, 20, 40, 120]) {
    await page.evaluate((top) => window.scrollTo(0, top), y);
    await page.waitForTimeout(200);
    heroHeights.push(await page.evaluate(() => Math.round(document.querySelector(".hero--plan")?.getBoundingClientRect().height || 0)));
  }
  if (new Set(heroHeights).size > 1) fail("Danas", `blok sa danima menja visinu pri skrolu: ${heroHeights.join(" → ")}`);
  await page.evaluate(() => window.scrollTo(0, 0));

  // Trening: tajmer odmora i mapa tela.
  await page.evaluate(() => (location.hash = "training"));
  await page.waitForTimeout(600);
  // Demo nema trening svakog dana (npr. subotom): izaberi prvi dan koji ga ima.
  if (!(await page.$(".training-exercise-row"))) {
    const dayChips = page.locator(".hero-day-chips .chip");
    const dayCount = await dayChips.count();
    for (let index = 0; index < dayCount; index += 1) {
      await dayChips.nth(index).click();
      await page.waitForTimeout(300);
      if (await page.$(".training-exercise-row")) break;
    }
  }
  // Red vežbe je naziv i doza; dodir otvara ekran vežbe sa odmorom, zamenom i serijama.
  const rowControls = await page.$$eval(".training-exercise-row >> nth=0 >> button", (nodes) => nodes.length).catch(() => -1);
  if (rowControls !== 1) fail("Trening", `red vežbe ima ${rowControls} dugmadi umesto jednog`);
  await page.click(".training-exercise-row .training-exercise-open");
  await page.waitForTimeout(400);
  if (!(await page.$(".wk-session .wk-sets"))) fail("Trening", "dodir na vežbu ne otvara ekran vežbe");
  // Razgledanje ne pokreće trening: zatvoren ekran ne ostavlja „trening u toku“.
  if (await page.$(".wk-session [data-wk-clock]")) fail("Trening", "sat treninga kreće pre prve radnje");
  await page.click("[data-action='wk-minimize']");
  await page.waitForTimeout(300);
  if ((await page.$(".wk-session")) || (await page.$("[data-action='wk-resume']"))) fail("Trening", "zatvorena vežba je ostavila trening u toku");
  await page.click(".training-exercise-row .training-exercise-open");
  await page.waitForTimeout(400);
  await page.click("[data-action='wk-rest-start']");
  await page.waitForTimeout(400);
  if (await page.$eval("[data-wk-rest]", (node) => node.hidden).catch(() => true)) fail("Trening", "tajmer odmora ne kreće");
  await page.click("[data-action='wk-rest-skip']");
  // Zamena vežbe se otvara iznad ekrana vežbe i zatvara nazad na njega.
  await page.click(".wk-session [data-action='open-exercise-swap']");
  await page.waitForTimeout(400);
  const swapOnTop = await page.evaluate(() => {
    const dialog = document.querySelector(".exercise-swap-dialog");
    if (!dialog) return false;
    const rect = dialog.getBoundingClientRect();
    const hit = document.elementFromPoint(rect.left + rect.width / 2, rect.top + 24);
    return Boolean(hit && dialog.contains(hit));
  });
  if (!swapOnTop) fail("Trening", "zamena vežbe nije iznad ekrana vežbe");
  await page.click("[data-action='close-exercise-swap'] >> nth=-1");
  await page.waitForTimeout(300);
  // Serije: čekiraj seriju, sačuvaj → vežba odrađena.
  await page.fill(".wk-sets [data-set-field='kg'][data-set-index='0']", "60");
  await page.fill(".wk-sets [data-set-field='reps'][data-set-index='0']", "8");
  await page.click(".wk-sets [data-action='toggle-set-done'][data-set-index='0']");
  await page.waitForTimeout(200);
  await page.click(".wk-primary");
  await page.waitForTimeout(400);
  await page.click("[data-action='wk-finish']");
  await page.waitForTimeout(400);
  await page.click("[data-action='wk-close-summary']");
  await page.waitForTimeout(400);
  const setSaved = await page.evaluate(() => ({
    open: Boolean(document.querySelector(".wk-session")),
    checked: Boolean(document.querySelector(".training-exercise-row .routine-checkbox")?.checked),
  }));
  if (setSaved.open || !setSaved.checked) fail("Trening", "unos serija se nije sačuvao");
  if (!(await page.$(".tmap"))) {
    await page.click("[data-action='toggle-training-map']");
    await page.waitForTimeout(1200);
  }
  // Filter mape: samo izabrani dan pa nazad na celu nedelju.
  await page.click("[data-action='set-training-map-scope'][data-scope='day']");
  await page.waitForTimeout(300);
  if (!(await page.$(".tmap-scope-btn.is-active[data-scope='day']"))) fail("Trening", "filter mape (dan) ne radi");
  await page.click("[data-action='set-training-map-scope'][data-scope='week']");
  await page.waitForTimeout(300);
  await page.click("button.tmap-row");
  await page.waitForTimeout(400);
  if (!(await page.$(".muscle-sheet-dialog"))) fail("Trening", "tap na mišić ne otvara vežbe");

  // Rutina: izmena (čekiranje) se čuva u pozadini posle 650 ms; to čuvanje
  // ne sme da zatvori otvorenu formu ni da obriše otkucan tekst.
  await page.keyboard.press("Escape");
  await page.evaluate(() => (location.hash = "routine"));
  await page.waitForTimeout(600);
  await page.click(".routine-habit-stack .routine-checkbox >> nth=0", { force: true });
  await page.waitForTimeout(100);
  await page.click(".routine-habits-section details.form-collapse > summary");
  await page.fill("#habit-name", "Čitanje 20 min");
  await page.waitForTimeout(1500);
  const draft = await page.evaluate(() => document.querySelector("#habit-name")?.value || "");
  if (draft !== "Čitanje 20 min") fail("Rutina", "čuvanje u pozadini obrisalo je tekst u otvorenoj formi");

  // Priprema hrane: iz plana stiže šta se kuva; izmerena težina menja podelu,
  // a plan obroka ostaje isti.
  await page.evaluate(() => (location.hash = "plan"));
  await page.waitForTimeout(600);
  const planBefore = await page.$$eval(".plan-meals-section .meal-card", (cards) => cards.map((card) => card.textContent.replace(/\s+/g, " ")).join("|"));
  await page.click("[data-action='open-prep-sheet']");
  await page.waitForTimeout(500);
  const batchCount = await page.$$eval(".mprep-batch", (cards) => cards.length);
  if (!batchCount) fail("Priprema hrane", "nema nijedne stavke za kuvanje iz demo plana");
  const measure = page.locator("input[data-prep-measure]").first();
  if (await measure.count()) {
    const key = await measure.getAttribute("data-prep-measure");
    await measure.fill("600");
    await measure.blur();
    await page.waitForTimeout(400);
    const sum = await page.evaluate((batchKey) => {
      const card = document.querySelector(`input[data-prep-measure="${batchKey}"]`).closest(".mprep-batch");
      return [...card.querySelectorAll(".mprep-portions strong")].reduce((total, node) => total + parseFloat(node.textContent), 0);
    }, key);
    if (Math.abs(sum - 600) > 10) fail("Priprema hrane", `podela posle merenja 600 g daje zbir ${sum} g`);
  }
  await page.keyboard.press("Escape");
  await page.waitForTimeout(400);
  if (await page.$(".mprep-dialog")) fail("Priprema hrane", "Escape ne zatvara prozor");
  const planAfter = await page.$$eval(".plan-meals-section .meal-card", (cards) => cards.map((card) => card.textContent.replace(/\s+/g, " ")).join("|"));
  if (planBefore !== planAfter) fail("Priprema hrane", "plan obroka se promenio posle pripreme");

  // Profil: redovi su sklopljeni, otvara se jedan po jedan, a radnje su unutra.
  // Profil je svoj ekran: naslov „Profil“, podtabovi samo Nalog i Obaveštenja,
  // a Ciljevi imaju samo Cilj i Nedeljno.
  await page.evaluate(() => (location.hash = "goals"));
  await page.waitForTimeout(500);
  const goalsNav = await page.$$eval(".app-main .sub-tabs [data-action='set-goals-view']", (nodes) => nodes.map((node) => node.dataset.view).join(","));
  if (goalsNav !== "cilj,nedeljno") fail("Profil", `podtabovi Ciljeva su „${goalsNav}“`);
  await page.evaluate(() => (location.hash = "profile"));
  await page.waitForTimeout(500);
  const profileScreen = await page.evaluate(() => ({
    title: document.querySelector(".workspace-header h1")?.textContent.trim(),
    nav: [...document.querySelectorAll(".app-main .sub-tabs [data-action='set-goals-view']")].map((node) => node.dataset.view).join(","),
  }));
  if (profileScreen.title !== "Profil" || profileScreen.nav !== "nalog,obavestenja") fail("Profil", `naslov „${profileScreen.title}“, podtabovi „${profileScreen.nav}“`);
  await page.click('[data-action="set-goals-view"][data-view="nalog"]');
  await page.waitForTimeout(400);
  if (await page.$('[data-action="export-data"]')) fail("Profil", "redovi nisu sklopljeni na početku");
  await page.click('[data-action="toggle-settings-row"][data-row="kopija"]');
  await page.waitForTimeout(300);
  if (!(await page.$('[data-action="export-data"]')) || !(await page.$("#import-json"))) fail("Profil", "„Rezervna kopija“ ne pokazuje izvoz i uvoz");
  await page.click('[data-action="toggle-settings-row"][data-row="nalog"]');
  await page.waitForTimeout(300);
  const openRows = await page.$$eval(".sfold.is-open", (rows) => rows.length);
  if (openRows !== 1 || !(await page.$('[data-action="sign-out"]'))) fail("Profil", `otvoreno redova: ${openRows}, ili nema „Odjavi se“`);
  // Danas na telefonu: pločice su jedan red koji se lista i ne širi stranicu.
  // Novo učitavanje vraća izabrani dan na danas: raniji koraci mogu da
  // ostave izabran budući dan (nedeljom), a on nema pločice.
  await page.setViewportSize({ width: 390, height: 844 });
  await page.evaluate(() => (location.hash = "plan"));
  await page.reload();
  await page.waitForTimeout(2500);
  const tileRow = await page.evaluate(() => {
    const row = document.querySelector(".today-tiles");
    if (!row) return { oneRow: false, scrolls: false, pageWide: false };
    const tops = [...row.children].map((tile) => Math.round(tile.getBoundingClientRect().top));
    return { oneRow: new Set(tops).size === 1, scrolls: row.scrollWidth > row.clientWidth, pageWide: document.documentElement.scrollWidth > window.innerWidth + 1 };
  });
  if (!tileRow.oneRow || !tileRow.scrolls) fail("Danas", "pločice nisu jedan red koji se lista");
  // Gornji tabovi na telefonu: naslov je prekidač (Trening / Trčanje) i staje u širinu ekrana.
  await page.evaluate(() => (location.hash = "training"));
  await page.waitForTimeout(500);
  const titleTabs = await page.evaluate(() => {
    const nav = document.querySelector(".group-seg-nav.title-tabs");
    return nav ? { fits: nav.scrollWidth <= nav.clientWidth + 1, labels: [...nav.children].map((node) => node.textContent.trim()).join("|") } : null;
  });
  if (!titleTabs || titleTabs.labels !== "Trening|Trčanje" || !titleTabs.fits) fail("Gornji tabovi", `naslov-tabovi: ${JSON.stringify(titleTabs)}`);
  await page.click('.group-seg-nav [data-tab="running"]');
  await page.waitForTimeout(500);
  if (!(await page.$('.group-seg-nav .is-active[data-tab="running"]'))) fail("Gornji tabovi", "dodir na „Trčanje“ ne menja tab");
  // Dnevnik ishrane po datumu: čekiran obrok upisuje spisak pojedenog za taj
  // dan, a detalji dana ga prikazuju. Odčekiranje vraća stanje.
  await page.evaluate(() => (location.hash = "plan"));
  await page.reload();
  await page.waitForTimeout(2500);
  const diary = await page.evaluate(async () => {
    const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
    const read = () => {
      for (const key of Object.keys(localStorage)) {
        try {
          const value = JSON.parse(localStorage.getItem(key));
          if (value && value.history && value.meta && Array.isArray(value.weeklyPlanEntries)) return value;
        } catch {}
      }
      return null;
    };
    const now = new Date();
    const today = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-${String(now.getDate()).padStart(2, "0")}`;
    const box = document.querySelector('.app-main [data-action="toggle-plan-meal-done"]:not(:checked)');
    if (!box) return { skipped: true };
    const kcalBefore = read().history[today]?.kcal || 0;
    const rowsBefore = (read().foodLog?.[today] || []).length;
    const label = box.dataset.mealLabel;
    box.click();
    await wait(900);
    const kcalAfter = read().history[today]?.kcal || 0;
    const rows = read().foodLog?.[today] || [];
    location.hash = "progress";
    await wait(900);
    // Dnevnik je u detaljima kartice „Ishrana i navike“.
    document.querySelector('[data-action="open-progress-detail"][data-detail="ishrana"]')?.click();
    await wait(600);
    document.querySelector(`.progress-history-section [data-date="${today}"]`)?.click();
    await wait(500);
    const detail = document.querySelector(".progress-history-section .history-day")?.textContent.replace(/\s+/g, " ") || "";
    location.hash = "plan";
    await wait(700);
    document.querySelector(`.app-main [data-action="toggle-plan-meal-done"][data-meal-label="${label}"]`)?.click();
    await wait(900);
    return { kcalBefore, kcalAfter, rowsBefore, rows: rows.length, firstName: rows[rows.length - 1]?.n || "", detail, kcalRestored: read().history[today]?.kcal || 0, rowsRestored: (read().foodLog?.[today] || []).length };
  });
  if (!diary.skipped) {
    if (!(diary.kcalAfter > diary.kcalBefore) || !(diary.rows > diary.rowsBefore)) fail("Dnevnik ishrane", `čekiran obrok nije upisan (${JSON.stringify({ ...diary, detail: undefined })})`);
    if (diary.firstName && !diary.detail.includes(diary.firstName)) fail("Dnevnik ishrane", `detalji dana ne pokazuju „${diary.firstName}“`);
    if (diary.kcalRestored !== diary.kcalBefore || diary.rowsRestored !== diary.rowsBefore) fail("Dnevnik ishrane", "odčekiranje ne vraća stanje dana");
  }

  // Danas, „Aktivnost i telo“: kalorije treninga i težina su pločice, obe u
  // kadru bez listanja u stranu; unos težine se otvara u samoj pločici.
  await page.setViewportSize({ width: 390, height: 844 });
  await page.evaluate(() => (location.hash = "plan"));
  await page.reload();
  await page.waitForTimeout(2500);
  const pair = await page.evaluate(() => {
    const tiles = [...document.querySelectorAll(".today-pair > .today-tile")];
    return {
      keys: tiles.map((tile) => (tile.className.match(/today-tile--(\w+)/) || [])[1]).join(","),
      inView: tiles.every((tile) => { const rect = tile.getBoundingClientRect(); return rect.left >= 0 && rect.right <= window.innerWidth + 1; }),
      rows: document.querySelectorAll(".today-rows, .today-row").length,
    };
  });
  if (pair.keys !== "burn,weight" || !pair.inView || pair.rows) fail("Danas", `kalorije treninga i težina nisu par pločica (${JSON.stringify(pair)})`);
  await page.evaluate(() => document.querySelector('.today-pair [data-action="toggle-quick-weight"]')?.click());
  await page.waitForTimeout(400);
  if (!(await page.$(".today-tile--weight #quick-weight"))) fail("Danas", "unos težine se ne otvara u pločici");
  await page.evaluate(() => document.querySelector('.today-pair [data-action="toggle-quick-weight"]')?.click());
  await page.waitForTimeout(300);
  // Ikone umesto emodžija na glavnim ekranima.
  for (const tab of ["plan", "training", "progress", "goals", "groups"]) {
    await page.evaluate((t) => (location.hash = t), tab);
    await page.waitForTimeout(500);
    const emoji = await page.evaluate(() => (document.querySelector(".app-main")?.innerText.match(/[\u{1F300}-\u{1FAFF}]/u) || [])[0] || "");
    if (emoji) fail("Ikone", `${tab}: emodži „${emoji}“ u tekstu`);
  }

  // Napredak → Pregled: tri kartice staju u jedan ekran, svaka vodi u svoje
  // detalje, a „Pregled“ vraća nazad.
  await page.setViewportSize({ width: 390, height: 844 });
  await page.evaluate(() => (location.hash = "progress"));
  await page.waitForTimeout(600);
  if (await page.$(".pov-back")) {
    await page.click(".pov-back");
    await page.waitForTimeout(400);
  }
  const overview = await page.evaluate(() => ({
    cards: [...document.querySelectorAll(".pov-card")].map((card) => card.dataset.detail).join(","),
    height: document.documentElement.scrollHeight,
    screen: window.innerHeight,
  }));
  if (overview.cards !== "telo,trening,ishrana") fail("Napredak", `kartice Pregleda su „${overview.cards}“`);
  if (overview.height > overview.screen * 1.3) fail("Napredak", `Pregled je dug ${overview.height}px (ekran ${overview.screen}px)`);
  for (const [detail, marker] of [["telo", ".wchart, .progress-overview-section"], ["trening", ".wkh-card"], ["ishrana", ".progress-history-section, .weekly-report-section"]]) {
    await page.click(`.pov-card[data-detail="${detail}"]`);
    await page.waitForTimeout(400);
    if (!(await page.$(`.pov-detail--${detail}`)) || !(await page.$(marker))) fail("Napredak", `kartica „${detail}“ ne otvara detalje`);
    await page.click(".pov-back");
    await page.waitForTimeout(400);
    if (!(await page.$(".pov-card"))) fail("Napredak", `„Pregled“ iz detalja „${detail}“ ne vraća na kartice`);
  }

  // Veći tekst (iOS veličina teksta do 130 %): ništa se ne odseca sa „…“ i
  // stranica se ne širi.
  for (const tab of ["plan", "training", "progress", "goals"]) {
    await page.evaluate((t) => {
      document.documentElement.style.fontSize = "130%";
      location.hash = t;
    }, tab);
    await page.waitForTimeout(600);
    const large = await page.evaluate(() => ({
      wide: document.documentElement.scrollWidth > window.innerWidth + 1,
      cut: [...document.querySelectorAll(".app-main *")]
        .filter((el) => {
          const style = getComputedStyle(el);
          const rect = el.getBoundingClientRect();
          return style.textOverflow === "ellipsis" && rect.width > 0 && rect.height > 0 && el.scrollWidth > el.clientWidth + 1;
        })
        .map((el) => el.textContent.trim().slice(0, 30))
        .slice(0, 3),
    }));
    if (large.wide) fail("Veći tekst", `${tab}: stranica je šira od ekrana`);
    if (large.cut.length) fail("Veći tekst", `${tab}: odsečeno „${large.cut.join("“, „")}“`);
  }
  await page.evaluate(() => (document.documentElement.style.fontSize = ""));

  // Računica: kalorije, makroi, voda, 1RM i skaliranje teksta, bez ekrana.
  const calc = await page.evaluate(() => {
    const c = window.__ftCalc;
    if (!c) return null;
    const male = { weightKg: 80, heightCm: 180, age: 30, sex: "male" };
    const lose = c.GOAL_MODES.find((mode) => mode.id === "lose");
    const heavy = c.splitMacros(1800, 150, lose);
    const rec = (activityLevel, targetMode, paceLevel) => c.getGoalRecommendation({ ...male, activityLevel }, { targetMode, paceLevel });
    return {
      bmrMale: c.getBmrEstimate(male),
      bmrFemale: c.getBmrEstimate({ weightKg: 60, heightCm: 165, age: 30, sex: "female" }),
      bmrMissing: c.getBmrEstimate({ weightKg: 80 }),
      maintain: rec("moderate", "maintain", "umereno").targetCalories,
      loseMild: rec("moderate", "lose", "blago").targetCalories,
      gain: rec("moderate", "gain", "umereno").targetCalories,
      loseFloor: rec("sedentary", "lose", "umereno").targetCalories,
      split: c.splitMacros(2484, 80, lose),
      heavyKcal: heavy.protein * 4 + heavy.fat * 9 + heavy.carbs * 4,
      heavyCarbKcal: heavy.carbs * 4,
      water: [80, 0, 200, 30].map((kg) => c.suggestWaterMl(kg)),
      grams: c.calculateEntry({ kcal: 200, protein: 10, carbs: 20, fat: 5 }, 150),
      piece: c.calculateEntry({ servingUnit: "piece", kcal: 80, protein: 6, carbs: 1, fat: 5 }, 2),
      totals: c.getDayTotals([{ totals: { kcal: 100, protein: 1, carbs: 2, fat: 3 } }, { totals: { kcal: 50.5, protein: 1, carbs: 2, fat: 3 } }]),
      orm: [c.estimateOneRepMax(100, "5"), c.estimateOneRepMax(100, "1"), c.estimateOneRepMax(100, "15"), c.estimateOneRepMax(0, "5")],
      text: [17, 19, 23, 53, 14, 0, 17.2].map((px) => c.getSystemTextScale(px)),
    };
  });
  if (!calc) fail("Računica", "funkcije nisu dostupne testu");
  else {
    const expect = (name, actual, wanted) => {
      if (JSON.stringify(actual) !== JSON.stringify(wanted)) fail("Računica", `${name}: ${JSON.stringify(actual)}, očekivano ${JSON.stringify(wanted)}`);
    };
    expect("BMR muškarac 80 kg/180 cm/30 g", calc.bmrMale, 1780);
    expect("BMR žena 60 kg/165 cm/30 g", calc.bmrFemale, 1320);
    expect("BMR bez podataka", calc.bmrMissing, null);
    expect("održavanje, umerena aktivnost", calc.maintain, 2759);
    expect("mršavljenje 0,25 kg/ned", calc.loseMild, 2484);
    expect("masa 0,25 kg/ned", calc.gain, 3034);
    expect("mršavljenje ne ide ispod BMR", calc.loseFloor, 1780);
    expect("makroi 2484 kcal/80 kg", calc.split, { protein: 176, fat: 64, carbs: 301 });
    if (Math.abs(calc.heavyKcal - 1800) > 8) fail("Računica", `makroi za 150 kg ne daju cilj: ${calc.heavyKcal} kcal umesto 1800`);
    if (calc.heavyCarbKcal < 1800 * 0.2 - 4) fail("Računica", `UH ispod 20 % kalorija: ${calc.heavyCarbKcal} kcal`);
    expect("voda", calc.water, [2750, 2500, 4000, 1500]);
    expect("namirnica na 100 g, 150 g", calc.grams, { kcal: 300, protein: 15, carbs: 30, fat: 7.5 });
    expect("namirnica po komadu, 2 kom", calc.piece, { kcal: 160, protein: 12, carbs: 2, fat: 10 });
    expect("zbir dana", calc.totals, { kcal: 150.5, protein: 2, carbs: 4, fat: 6 });
    expect("1RM", [Math.round(calc.orm[0] * 10) / 10, calc.orm[1], calc.orm[2], calc.orm[3]], [116.7, 100, null, null]);
    expect("veličina teksta", calc.text, [1, 1.12, 1.3, 1.3, 0.88, 1, 1]);
  }

  // Naziv recepta se unosi u prozoru aplikacije, ne u sistemskom prompt-u.
  let nativeDialogs = 0;
  const countDialog = (dialog) => {
    nativeDialogs += 1;
    dialog.dismiss().catch(() => {});
  };
  page.on("dialog", countDialog);
  await page.evaluate(() => (location.hash = "plan"));
  await page.waitForTimeout(600);
  const promptFlow = await page.evaluate(async () => {
    const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
    const recipes = () => {
      for (const key of Object.keys(localStorage)) {
        try {
          const value = JSON.parse(localStorage.getItem(key));
          if (value && Array.isArray(value.favoriteMeals) && value.meta) return value.favoriteMeals.map((meal) => meal.name);
        } catch {}
      }
      return [];
    };
    const open = async () => {
      if (!document.querySelector('[data-action="save-meal-as-favorite"]')) {
        document.querySelector(".meal-more-toggle")?.click();
        await wait(400);
      }
      document.querySelector('[data-action="save-meal-as-favorite"]')?.click();
      await wait(400);
      return document.querySelector(".prompt-sheet-input");
    };
    if (!(await open())) return { opened: false };
    const before = recipes().length;
    document.querySelector('.prompt-sheet [data-prompt="no"]').click();
    await wait(500);
    const afterCancel = recipes().length;
    const input = await open();
    input.value = " ";
    input.dispatchEvent(new Event("input"));
    const emptyBlocked = document.querySelector(".prompt-sheet-yes").disabled;
    input.value = "Smoke recept";
    input.dispatchEvent(new Event("input"));
    document.querySelector(".prompt-sheet-yes").click();
    await wait(1200);
    return { opened: true, cancelKept: before === afterCancel, emptyBlocked, saved: recipes().includes("Smoke recept"), closed: !document.querySelector(".prompt-sheet") };
  });
  if (!promptFlow.opened) fail("Naziv recepta", "prozor za naziv se ne otvara");
  else if (!promptFlow.cancelKept || !promptFlow.emptyBlocked || !promptFlow.saved || !promptFlow.closed) fail("Naziv recepta", JSON.stringify(promptFlow));
  if (nativeDialogs) fail("Naziv recepta", "otvoren je sistemski prozor pregledača");
  page.off("dialog", countDialog);

  // Zaštita od pada: greška u iscrtavanju pokazuje poruku sa oporavkom umesto
  // praznog ekrana, a posle zatvaranja aplikacija radi dalje.
  await page.evaluate(() => {
    window.__ftCrashTest = true;
    location.hash = "progress";
  });
  await page.waitForTimeout(600);
  const crash = await page.evaluate(() => ({
    shown: Boolean(document.querySelector("#crash-recovery [data-crash='reload']")),
    contentKept: (document.querySelector(".app-main")?.textContent || "").length > 50,
  }));
  if (!crash.shown) fail("Zaštita od pada", "greška u iscrtavanju ne pokazuje poruku za oporavak");
  if (!crash.contentKept) fail("Zaštita od pada", "ekran je ostao prazan");
  await page.evaluate(() => {
    window.__ftCrashTest = false;
    document.querySelector("#crash-recovery [data-crash='close']")?.click();
    location.hash = "training";
  });
  await page.waitForTimeout(600);
  if (await page.$("#crash-recovery")) fail("Zaštita od pada", "poruka se ne zatvara");
  if (!(await page.$('.group-seg-nav .is-active[data-tab="training"]'))) fail("Zaštita od pada", "posle zatvaranja aplikacija ne radi dalje");
  await page.evaluate(() => window.dispatchEvent(new ErrorEvent("error", { error: new Error("proba"), message: "proba" })));
  await page.waitForTimeout(300);
  if (!/Radnja nije uspela/.test(await page.evaluate(() => document.querySelector(".feedback-toast")?.textContent || ""))) fail("Zaštita od pada", "neuhvaćena greška u radnji ne daje obaveštenje");

  // Trening u toku: početak, serija sa odmorom, sledeća vežba, smanjivanje,
  // nastavak posle ponovnog učitavanja i rezime sa izmerenim trajanjem.
  await page.evaluate(() => (location.hash = "training"));
  await page.waitForTimeout(500);
  const pickTrainingDay = async () => {
    for (const weekday of ["Ponedeljak", "Utorak", "Sreda", "Cetvrtak", "Petak", "Subota", "Nedelja"]) {
      if (await page.$('.app-main [data-action="wk-start"], .app-main [data-action="wk-resume"]')) return true;
      await page.evaluate((day) => document.querySelector(`.app-main [data-action="select-weekday"][data-weekday="${day}"]`)?.click(), weekday);
      await page.waitForTimeout(400);
    }
    return Boolean(await page.$('.app-main [data-action="wk-start"], .app-main [data-action="wk-resume"]'));
  };
  const tap = async (selector) => {
    await page.evaluate((sel) => document.querySelector(sel)?.click(), selector);
    await page.waitForTimeout(450);
  };
  if (!(await pickTrainingDay())) fail("Trening u toku", "nema dugmeta „Započni trening“");
  else {
    await tap('[data-action="wk-start"]');
    if (!(await page.$(".wk-session .wk-sets"))) fail("Trening u toku", "ekran vežbe se ne otvara");
    else {
      const firstName = await page.$eval(".wk-name", (node) => node.textContent.trim());
      await page.fill('.wk-sets [data-set-field="kg"][data-set-index="0"]', "42.5");
      await page.fill('.wk-sets [data-set-field="reps"][data-set-index="0"]', "9");
      await tap('.wk-sets [data-action="toggle-set-done"][data-set-index="0"]');
      if (await page.$eval("[data-wk-rest]", (node) => node.hidden)) fail("Trening u toku", "odmor ne kreće posle čekirane serije");
      await tap('[data-action="wk-rest-skip"]');
      await tap(".wk-primary");
      const secondName = await page.$eval(".wk-name", (node) => node.textContent.trim()).catch(() => "");
      if (!secondName || secondName === firstName) fail("Trening u toku", "„Sačuvaj i dalje“ ne prelazi na sledeću vežbu");
      const logged = await page.evaluate((name) => {
        for (const key of Object.keys(localStorage)) {
          try {
            const value = JSON.parse(localStorage.getItem(key));
            if (value && Array.isArray(value.trainingProgressLogs) && value.meta) return value.trainingProgressLogs.find((log) => log.exerciseName === name) || null;
          } catch {}
        }
        return null;
      }, firstName);
      if (!logged || logged.weightKg !== 42.5 || logged.sets?.[0]?.reps !== 9) fail("Trening u toku", `serija nije upisana (${JSON.stringify(logged).slice(0, 160)})`);
      await tap('[data-action="wk-minimize"]');
      if (await page.$(".wk-session")) fail("Trening u toku", "ekran se ne smanjuje");
      await page.reload();
      await page.waitForTimeout(2500);
      await page.evaluate(() => (location.hash = "training"));
      await page.waitForTimeout(500);
      if (!(await pickTrainingDay()) || !(await page.$('[data-action="wk-resume"]'))) fail("Trening u toku", "započet trening se ne vraća posle ponovnog učitavanja");
      else {
        await tap('[data-action="wk-resume"]');
        const resumedName = await page.$eval(".wk-name", (node) => node.textContent.trim()).catch(() => "");
        if (resumedName !== secondName) fail("Trening u toku", `nastavak nije na vežbi na kojoj je stao („${resumedName}“ umesto „${secondName}“)`);
        await tap('[data-action="wk-finish"]');
        const summary = await page.$eval(".wk-summary-body", (node) => node.textContent.replace(/\s+/g, " ")).catch(() => "");
        if (!/Trening završen/.test(summary) || !/trajanje/.test(summary)) fail("Trening u toku", `rezime: ${summary.slice(0, 120)}`);
        const entry = await page.evaluate(() => {
          for (const key of Object.keys(localStorage)) {
            try {
              const value = JSON.parse(localStorage.getItem(key));
              if (value && Array.isArray(value.workoutHistory) && value.meta) return value.workoutHistory.find((item) => item.durationSec >= 0 && "durationSec" in item) || null;
            } catch {}
          }
          return null;
        });
        if (!entry || !(entry.done >= 1)) fail("Trening u toku", "završen trening nije u dnevniku sa trajanjem");
        await tap('[data-action="wk-close-summary"]');
        if (await page.$(".wk-session")) fail("Trening u toku", "rezime se ne zatvara");
        if (await page.evaluate(() => localStorage.getItem("fit-workout-session-v1"))) fail("Trening u toku", "završena sesija je ostala sačuvana");
      }
    }
  }

  // Dnevnik treninga: čekiran trening ostaje zapisan po datumu i preživi
  // ponedeljak, kad se čekiranja brišu.
  await page.evaluate(() => (location.hash = "training"));
  await page.waitForTimeout(500);
  for (const weekday of ["Ponedeljak", "Utorak", "Sreda", "Cetvrtak", "Petak", "Subota", "Nedelja"]) {
    if (await page.$('.app-main [data-action="toggle-training-template-done"]')) break;
    await page.evaluate((day) => document.querySelector(`.app-main [data-action="select-weekday"][data-weekday="${day}"]`)?.click(), weekday);
    await page.waitForTimeout(400);
  }
  const readStore = () =>
    page.evaluate(() => {
      for (const key of Object.keys(localStorage)) {
        try {
          const value = JSON.parse(localStorage.getItem(key));
          if (value && Array.isArray(value.workoutHistory) && value.meta) return { key, weekId: value.meta.weekId, history: value.workoutHistory, checked: Object.keys(value.trainingCompletionsByWeekday || {}).length };
        } catch {}
      }
      return null;
    });
  const allDone = await page.evaluate(() => {
    const boxes = [...document.querySelectorAll('.app-main [data-action="toggle-training-exercise"]')];
    return boxes.length > 0 && boxes.every((box) => box.checked || box.getAttribute("aria-pressed") === "true" || box.getAttribute("aria-checked") === "true");
  });
  if (!allDone) {
    await page.evaluate(() => document.querySelector('.app-main [data-action="toggle-training-template-done"]')?.click());
    await page.waitForTimeout(600);
  }
  const logged = await readStore();
  const current = logged?.history.find((entry) => entry.weekId === logged.weekId && entry.done > 0 && entry.done === entry.total);
  if (!current) fail("Dnevnik treninga", `završen trening nije zapisan (${JSON.stringify(logged?.history || null).slice(0, 200)})`);
  const rowText = await page.evaluate(() => {
    const details = document.querySelector("#workout-history-details");
    if (details) details.open = true;
    return details?.querySelector(".wkh-list")?.textContent.replace(/\s+/g, " ") || "";
  });
  if (current && !rowText.includes(current.name)) fail("Dnevnik treninga", `„${current.name}“ se ne vidi u Istoriji treninga`);
  if (logged) {
    await page.waitForTimeout(1200);
    await page.evaluate((key) => {
      const value = JSON.parse(localStorage.getItem(key));
      value.meta.weekId = "2020-01-06";
      value.workoutHistory = [];
      localStorage.setItem(key, JSON.stringify(value));
    }, logged.key);
    await page.reload();
    await page.waitForTimeout(2500);
    const after = await readStore();
    const archived = after?.history.find((entry) => entry.weekId === "2020-01-06" && entry.done > 0 && /^2020-01-(0[6-9]|1[0-2])$/.test(entry.date));
    if (!archived) fail("Dnevnik treninga", `trening prošle nedelje nije sačuvan pre brisanja čekiranja (${JSON.stringify(after?.history || null).slice(0, 200)})`);
    if (after?.checked) fail("Dnevnik treninga", "čekiranja nisu obrisana za novu nedelju");
  }
  if (tileRow.pageWide) fail("Danas", "red pločica širi stranicu u stranu");

  errors.forEach((message) => fail("radnje", `JS greška: ${message}`));
  await close();
  console.log("  ✓ radnje (namirnica, tajmer, mapa tela, forma tokom čuvanja, priprema hrane)");
}

async function checkSignedOut() {
  const { page, errors, close } = await openPage({ mode: "out" });
  await page.goto(base);
  await page.waitForTimeout(1200);
  if (!(await page.$("#auth-form"))) fail("prijava", "nema forme za prijavu");
  errors.forEach((message) => fail("prijava", `JS greška: ${message}`));
  await close();
  console.log("  ✓ prijava");
}

// iOS aplikacija (Capacitor): lažni most kao u WKWebView-u. Proverava da
// nativni sloj ne puca, da se splash skida, da nema service worker-a ni
// Google fonta, i da uključen podsetnik zakaže lokalna obaveštenja.
async function checkNative() {
  const label = "iOS app 390px";
  const { page, errors, close } = await openPage({ width: 390 });
  let fontRequested = false;
  page.on("request", (request) => {
    if (/fonts\.googleapis\.com/.test(request.url())) fontRequested = true;
  });
  await page.addInitScript(() => {
    window.__nativeCalls = [];
    window.__pendingActions = [];
    window.Capacitor = {
      isNativePlatform: () => true,
      getPlatform: () => "ios",
      nativePromise: (plugin, method, options) => {
        window.__nativeCalls.push([plugin, method, options]);
        if (method === "checkPermissions" || method === "requestPermissions") return Promise.resolve({ display: "granted" });
        if (method === "getPending") return Promise.resolve({ notifications: [] });
        if (plugin === "FitHealth" && method === "isAvailable") return Promise.resolve({ available: true });
        if (plugin === "FitHealth" && method === "requestAuthorization") return Promise.resolve({ requested: true });
        if (plugin === "FitApp" && method === "biometryType") return Promise.resolve({ type: "faceID", available: true });
        if (plugin === "FitApp" && method === "takePendingActions") {
          const actions = window.__pendingActions || [];
          window.__pendingActions = [];
          return Promise.resolve({ actions });
        }
        if (plugin === "FitHealth" && method === "readRuns") {
          const date = new Date();
          const key = `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
          return Promise.resolve({ runs: [{ id: "HK-RUN-1", date: key, start: date.toISOString(), durationSec: 1834, distanceKm: 5.234, avgHr: 151, maxHr: 172 }] });
        }
        if (plugin === "FitHealth" && method === "readDays") {
          const day = (offset) => {
            const date = new Date();
            date.setDate(date.getDate() - offset);
            return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
          };
          return Promise.resolve({
            days: [
              { date: day(1), steps: 9100.4, moveKcal: 512.3, sleepHours: 7.25 },
              { date: day(0), steps: 6420.7, moveKcal: 318.6, exerciseMin: 34.2, sleepHours: 6.8, weightKg: 81.37, workouts: [{ name: "Trčanje", durationSec: 1800, kcal: 290 }] },
            ],
          });
        }
        return Promise.resolve({});
      },
      nativeCallback: (plugin, method, options) => {
        window.__nativeCalls.push([plugin, method, options]);
        return "1";
      },
    };
  });
  await page.goto(`${base}#profile`);
  await page.waitForTimeout(1500);
  const boot = await page.evaluate(() => ({
    native: document.documentElement.classList.contains("is-native-ios"),
    splash: window.__nativeCalls.some((call) => call[0] === "SplashScreen" && call[1] === "hide"),
    tabBar: getComputedStyle(document.querySelector(".tab-bar")).borderRadius,
  }));
  if (!boot.native) fail(label, "nema klase is-native-ios");
  if (!boot.splash) fail(label, "splash se ne skida");
  if (!boot.tabBar.startsWith("999")) fail(label, `tab bar nije kapsula (${boot.tabBar})`);
  if (fontRequested) fail(label, "učitava Google font");
  await page.click('[data-action="set-goals-view"][data-view="obavestenja"]');
  await page.waitForTimeout(300);
  const summary = page.locator('input[data-path="summary.on"]');
  if (!(await summary.isChecked())) await summary.click({ force: true });
  await page.waitForTimeout(2500);
  const scheduled = await page.evaluate(
    () => window.__nativeCalls.filter((call) => call[1] === "schedule").at(-1)?.[2]?.notifications?.length || 0
  );
  if (!scheduled) fail(label, "uključen rezime dana ne zakazuje obaveštenje");
  // Apple Zdravlje: poveži → današnji dan se upiše i prikaže na Danas.
  await page.evaluate(() => (location.hash = "plan"));
  await page.waitForTimeout(600);
  const connect = page.locator('[data-action="connect-health"]').first();
  if (!(await connect.count())) {
    fail(label, "nema dugmeta „Poveži Zdravlje“");
  } else {
    await connect.click();
    await page.waitForTimeout(1200);
    const health = await page.evaluate(() => document.querySelector(".plan-health-section")?.textContent || "");
    if (!/6\.421 koraka|6\s?421 koraka/.test(health)) fail(label, "koraci iz Zdravlja se ne vide na Danas");
    if (!/Trčanje/.test(health)) fail(label, "trening iz Zdravlja se ne vidi");
    // Izabran juče: Zdravlje i pločice pokazuju juče, ne danas (osim ponedeljkom,
    // kad je juče prošla nedelja i dan nije u dnevniku).
    const yesterday = await page.evaluate(() => {
      const names = ["Nedelja", "Ponedeljak", "Utorak", "Sreda", "Cetvrtak", "Petak", "Subota"];
      const date = new Date();
      date.setDate(date.getDate() - 1);
      return new Date().getDay() === 1 ? "" : names[date.getDay()];
    });
    const dayChip = yesterday ? page.locator(`.chip[data-action="select-weekday"][data-weekday="${yesterday}"]`).first() : null;
    if (dayChip && (await dayChip.count())) {
      await dayChip.click();
      await page.waitForTimeout(400);
      const past = await page.evaluate(() => ({
        health: document.querySelector(".plan-health-section")?.textContent || "",
        steps: document.querySelector(".today-tile--steps .today-tile-value")?.textContent || "",
      }));
      if (!/9\.100 koraka|9\s?100 koraka/.test(past.health)) fail(label, `Zdravlje za juče ne pokazuje jučerašnje korake (${past.health.slice(0, 80)})`);
      if (/6\.421/.test(past.health)) fail(label, "Zdravlje za juče pokazuje današnje podatke");
      if (!/9\.100|9\s?100/.test(past.steps)) fail(label, `pločica Koraci za juče: ${past.steps}`);
    }
  }
  // Widget „Danas“ dobija sažetak dana.
  const widget = await page.evaluate(() => window.__nativeCalls.filter((call) => call[0] === "FitApp" && call[1] === "updateWidget").at(-1)?.[2] || null);
  if (!widget || !(widget.kcalGoal > 0) || !/^\d{4}-\d{2}-\d{2}$/.test(widget.date || "")) fail(label, `widget nema sažetak dana (${JSON.stringify(widget)})`);
  // Siri/Prečica: radnja iz reda se primeni posle učitavanja.
  await page.evaluate(() => {
    window.__pendingActions = ["coffee-1"];
    document.dispatchEvent(new Event("visibilitychange"));
  });
  await page.waitForTimeout(500);
  const drained = await page.evaluate(() => !(window.__pendingActions || []).length && /\+1 kafa/.test(document.querySelector(".feedback-toast")?.textContent || ""));
  if (!drained) fail(label, "radnje iz Siri/Prečica se ne preuzimaju");
  // Trčanje iz Zdravlja: novo trčanje je upisano i vidi se na Trčanju.
  await page.evaluate(() => (location.hash = "running"));
  await page.waitForTimeout(600);
  const running = await page.evaluate(() => document.querySelector("main")?.textContent || document.body.textContent || "");
  if (!/5[,.]23 km|5[,.]2 km/.test(running)) fail(label, "trčanje iz Zdravlja nije upisano");
  if (!/Trčanja sa sata stižu sama/.test(running)) fail(label, "nema napomene o trčanju iz Zdravlja");
  // Voda: podsetnici sa dugmetom „+250 ml“ i registrovane radnje.
  await page.evaluate(() => (location.hash = "profile"));
  await page.waitForTimeout(400);
  const notifyView = page.locator('[data-action="set-goals-view"][data-view="obavestenja"]');
  if (await notifyView.count()) await notifyView.click();
  await page.waitForTimeout(300);
  const water = page.locator('input[data-path="water.on"]');
  if (await water.count()) {
    // Prekidač je desno u zaglavlju kartice; na sredinu ekrana, da ga traka sa tabovima ne pokrije.
    await water.evaluate((node) => node.scrollIntoView({ block: "center", behavior: "instant" }));
    if (!(await water.isChecked())) await water.click({ force: true });
    await page.waitForTimeout(2500);
    const notify = await page.evaluate(() => ({
      types: window.__nativeCalls.some((call) => call[1] === "registerActionTypes"),
      water: (window.__nativeCalls.filter((call) => call[1] === "schedule").at(-1)?.[2]?.notifications || []).filter((item) => item.actionTypeId === "FT_WATER").length,
      status: document.querySelector("[data-native-notify-status]")?.textContent || "",
    }));
    if (!notify.types) fail(label, "radnje na obaveštenjima nisu registrovane");
    if (!notify.water) fail(label, "voda nije zakazana sa dugmetom +250 ml");
    if (!/zakazano/.test(notify.status)) fail(label, `status obaveštenja: ${notify.status.trim()}`);
  }
  // Podrška: poruke stižu u zadatom prozoru, bez ponavljanja, i ne probijaju
  // iOS ograničenje od 64 zakazana obaveštenja.
  const support = page.locator('input[data-path="support.on"]');
  if (await support.count()) {
    await support.evaluate((node) => node.scrollIntoView({ block: "center", behavior: "instant" }));
    if (!(await support.isChecked())) await support.click({ force: true });
    await page.waitForTimeout(2500);
    const info = await page.evaluate(() => {
      const all = window.__nativeCalls.filter((call) => call[1] === "schedule").at(-1)?.[2]?.notifications || [];
      const mine = all.filter((item) => item.threadIdentifier === "podrska");
      const minutes = mine.map((item) => { const at = new Date(item.schedule.at); return at.getHours() * 60 + at.getMinutes(); });
      return {
        total: all.length,
        count: mine.length,
        empty: mine.filter((item) => !item.body || !item.title).length,
        unique: new Set(mine.map((item) => item.body)).size,
        outside: minutes.filter((minute) => minute < 9 * 60 || minute > 20 * 60).length,
        past: mine.filter((item) => new Date(item.schedule.at).getTime() <= Date.now()).length,
        preview: document.querySelector("#support-preview-text")?.textContent || "",
      };
    });
    if (info.count < 5 || info.count > 21) fail(label, `podrška: zakazano ${info.count} poruka`);
    if (info.empty) fail(label, "podrška: poruka bez teksta ili naslova");
    if (info.unique !== info.count) fail(label, `podrška: ponavljaju se poruke (${info.unique}/${info.count})`);
    if (info.outside) fail(label, "podrška: poruka van prozora 09–20 h");
    if (info.past) fail(label, "podrška: poruka zakazana u prošlosti");
    if (info.total > 60) fail(label, `zakazano ${info.total} obaveštenja (iOS dozvoljava 64)`);
    if (!info.preview) fail(label, "podrška: nema primera poruke u podešavanjima");
  } else {
    fail(label, "nema prekidača za poruke podrške");
  }
  errors.forEach((message) => fail(label, `JS greška: ${message}`));
  await close();
  console.log(`  ✓ ${label}`);
}

console.log(`Smoke test: ${root}`);
try {
  for (const theme of ["light", "dark"]) {
    for (const width of [390, 360, 1280]) {
      await checkTabs(width, theme, "demo");
    }
  }
  await checkTabs(768, "light", "demo");
  await checkTabs(390, "light", "new");
  await checkSignedOut();
  await checkActions();
  await checkNative();
} catch (error) {
  fail("test", error.message);
} finally {
  await browser.close();
  server.close();
}

if (failures.length) {
  console.log(`\n${failures.length} problem(a). Deploy se zaustavlja.`);
  process.exit(1);
}
console.log("\nSve prošlo.");
