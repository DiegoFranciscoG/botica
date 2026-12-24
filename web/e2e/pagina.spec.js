import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";
import { existsSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { join } from "node:path";

const pages = {
  portada: "",
  provincia: "#/provincia/azuay",
  hospital: "#/hospital/vicente-corral-moscoso",
  medicina: "#/medicina/losartan-solido-oral-50-mg",
  avisar: "#/avisar",
  pedir: "#/pedir",
  "cómo sabemos": "#/como-sabemos",
};

test.beforeEach(async ({ page }) => {
  page.on("pageerror", (error) => {
    throw error;
  });
});

async function looksRight(page, hash) {
  await page.goto(hash);
  await expect(page.locator("h1")).toBeVisible();
  await expect(page.locator(".espera")).toHaveCount(0);
  const { violations } = await new AxeBuilder({ page }).analyze();
  expect(violations.map((v) => `${v.id}: ${v.nodes[0].target}`)).toEqual([]);
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBe(0);
}

for (const [name, hash] of Object.entries(pages)) {
  test(`${name}: accesible y sin desbordarse`, async ({ page }) => looksRight(page, hash));
}

// Un boletín con compras armado por el mismo programa de Python, con compras de prueba:
//   python forecast/tests/ejemplo.py CARPETA && BOTICA_BOLETIN=CARPETA npm run e2e
// Se le entrega solo a este navegador; no toca la página.
test.describe("con compras leídas", () => {
  const folder = process.env.BOTICA_BOLETIN;
  test.skip(!folder, "falta BOTICA_BOLETIN");
  let index;

  test.beforeEach(async ({ page }) => {
    index = JSON.parse(await readFile(join(folder, "index.json"), "utf8"));
    await page.route("**/bulletin/**", (route) => {
      const path = join(folder, new URL(route.request().url()).pathname.split("/bulletin/")[1]);
      return existsSync(path) ? route.fulfill({ path }) : route.fulfill({ status: 404 });
    });
  });

  test("portada, hospital, medicina y método: accesibles y sin desbordarse", async ({ page }) => {
    const hospital = index.hospitals.find((h) => h.late > 0);
    const medicine = index.medicines.find((m) => m.tracked > 6);
    for (const hash of ["", `#/hospital/${hospital.id}`, `#/medicina/${medicine.id}`, "#/como-sabemos"]) {
      await looksRight(page, hash);
      await page.goto("about:blank");
    }
  });

  test("de la última compra a la carta", async ({ page }) => {
    const [latest] = index.recent;
    await page.goto("");
    await expect(page.locator(".estado")).toContainText("Compras públicas hasta el");
    const section = page.locator(".llegadas");
    await expect(section.getByRole("listitem")).toHaveCount(index.recent.length);
    await expect(section).toContainText(latest.process);
    await section.getByRole("heading", { level: 3 }).first().getByRole("link").last().click();
    await expect(page.getByRole("heading", { name: "Lo que compró hace poco" })).toBeVisible();
    await expect(page.locator(".compras.oficiales").first()).toContainText(latest.process);

    await page.goto(`#/pedir/${latest.hospital}/${latest.medicine}`);
    const paper = page.getByRole("article");
    await expect(paper).toContainText(`es el proceso ${latest.process}`);
    await page.getByLabel(/Contar en la carta/).uncheck();
    await expect(paper).not.toContainText(latest.process);
  });
});

test("se busca con el teclado, sin tildes", async ({ page }) => {
  await page.goto("");
  const search = page.getByRole("combobox", { name: /qué medicina te falta/i });
  await search.fill("losartan 50");
  await expect(page.getByRole("option").first()).toContainText("Losartán");
  await search.press("ArrowDown");
  await search.press("ArrowUp");
  await search.press("Enter");
  await expect(page.locator("h1")).toHaveText("Losartán 50 mg");
  await expect(page.locator("h1")).toBeFocused();
  await expect(page).toHaveTitle("Losartán 50 mg · botica");
});

test("del mueble a la provincia y de ahí al hospital", async ({ page }) => {
  await page.goto("");
  await expect(page.locator(".casilleros li")).toHaveCount(24);
  await page.getByRole("button", { name: "Vitales" }).click();
  await expect(page.getByRole("heading", { name: "4 provincias pasan de la mitad." })).toBeVisible();
  await page.locator(".casilleros").getByRole("link", { name: /Azuay/ }).click();
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Azuay");
  await page.getByRole("link", { name: "Hospital Vicente Corral Moscoso" }).click();
  await expect(page.getByText("Bajó 17 puntos desde septiembre de 2025.")).toBeVisible();
});

test("el cuadrito está a escala: 822 de 4.300.000", async ({ page }) => {
  await page.goto("");
  const all = await page.locator(".falta").boundingBox();
  const little = await page.locator(".cuadrito").boundingBox();
  const share = (little.width * little.height) / (all.width * all.height);
  expect(share / (822 / 4_300_000)).toBeGreaterThan(0.97);
  expect(share / (822 / 4_300_000)).toBeLessThan(1.03);
});

test("la carta no sale del navegador", async ({ page }) => {
  const requests = [];
  await page.goto("#/pedir/vicente-corral-moscoso/losartan-solido-oral-50-mg");
  await expect(page.locator("h1")).toBeVisible();
  page.on("request", (request) => requests.push(request.url()));
  await page.getByLabel("Tu nombre").fill("Rosa Quizhpi");
  await page.getByLabel("Tu cédula").fill("0100000000");
  const paper = page.getByRole("article");
  await expect(paper).toContainText("Yo, Rosa Quizhpi, con cédula 0100000000");
  await expect(paper).toContainText("Losartán 50 mg");
  expect(requests).toEqual([]);
  await page.emulateMedia({ media: "print" });
  await expect(paper).toBeVisible();
  await expect(page.getByLabel("Tu nombre")).toBeHidden();
});

async function fillReport(page, hospital, medicine) {
  await page.getByLabel("Fui a la farmacia del").fill(hospital);
  await page.getByRole("option", { name: new RegExp(hospital, "i") }).first().click();
  await page.getByLabel("a pedir").fill(medicine);
  await page.getByRole("option", { name: new RegExp(medicine, "i") }).first().click();
  await page.getByText("no había", { exact: true }).click();
  await page.locator("form button[type=submit]").click();
}

test("sin servidor, la visita se queda aquí, entra en la carta y se puede borrar", async ({ page }) => {
  test.skip(Boolean(process.env.BOTICA_URL), "esta copia sí tiene servidor");
  await page.goto("#/avisar");
  await page.getByRole("button", { name: "Anotarlo" }).click();
  await expect(page.getByRole("alert")).toHaveText("Falta elegir el hospital de la lista.");
  await fillReport(page, "Corral Moscoso", "Losartán 50");
  await expect(page.locator("h1")).toHaveText("Anotado.");
  await page.reload();
  await page.goto("#/pedir/vicente-corral-moscoso/losartan-solido-oral-50-mg");
  await expect(page.getByRole("article")).toContainText("Pedí esta medicina en la farmacia del hospital el");
  await page.goto("#/avisar");
  await page.getByRole("button", { name: "Borrarlas de este navegador" }).click();
  await page.reload();
  await expect(page.locator("h1")).toBeVisible();
  await expect(page.getByRole("heading", { name: "Tus visitas" })).toHaveCount(0);
});

test("con servidor, el tercer aviso confirma y se ve en otra pantalla abierta", async ({ page, browser, request }, info) => {
  const url = process.env.BOTICA_URL;
  test.skip(!url, "hace falta un servidor con BOTICA_TRUST_PROXY=true y una base que se pueda ensuciar");
  const [hospital, name] = ["vicente-corral-moscoso", "Corral Moscoso"];
  const [medicine, label] =
    info.project.name === "telefono" ? ["losartan-solido-oral-100-mg", "Losartán 100"] : ["losartan-solido-oral-50-mg", "Losartán 50"];
  const visited_on = await page.evaluate(() => new Date().toLocaleDateString("en-CA", { timeZone: "America/Guayaquil" }));
  // Dos personas desde otras conexiones; la tercera es quien usa la página.
  for (const address of ["10.0.0.1", "10.0.0.2"]) {
    const answer = await request.post(new URL("api/v1/reports", url).href, {
      headers: { "x-forwarded-for": address },
      data: { hospital, medicine, outcome: "missing", visited_on },
    });
    expect(answer.status()).toBe(201);
  }
  const other = await (await browser.newContext()).newPage();
  await other.goto(url);
  await expect(other.locator(".casilleros li")).toHaveCount(24);
  await page.goto("#/avisar");
  await fillReport(page, name, label);
  await expect(page.locator("h1")).toHaveText("Gracias. Ya cuenta.");
  await expect(other.getByRole("listitem").filter({ hasText: label })).toContainText("3 de 3 personas no la encontraron.");
});
