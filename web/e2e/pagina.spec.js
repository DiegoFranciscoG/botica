import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

const pages = {
  portada: "",
  provincia: "#/provincia/azuay",
  hospital: "#/hospital/vicente-corral-moscoso",
  "hospital con compras": "#/hospital/hospital-de-muestra-achotillo-000",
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

for (const [name, hash] of Object.entries(pages)) {
  test(`${name}: accesible y sin desbordarse`, async ({ page }) => {
    await page.goto(hash);
    await expect(page.locator("h1")).toBeVisible();
    await expect(page.locator(".espera")).toHaveCount(0);
    const { violations } = await new AxeBuilder({ page }).analyze();
    expect(violations.map((v) => `${v.id}: ${v.nodes[0].target}`)).toEqual([]);
    const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    expect(overflow).toBe(0);
  });
}

test("se busca con el teclado, sin tildes", async ({ page }) => {
  await page.goto("");
  const search = page.getByRole("combobox", { name: /qué medicina te falta/i });
  await search.fill("losartan");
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
  await expect(page.getByRole("heading", { name: "Solo Chimborazo y Pastaza pasan de la mitad." })).toBeVisible();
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
  await page.getByRole("button", { name: "Contarlo" }).click();
}

test("sin servidor, el aviso se queda en el navegador", async ({ page }) => {
  test.skip(Boolean(process.env.BOTICA_URL), "esta copia sí tiene servidor");
  await page.goto("#/avisar");
  await page.getByRole("button", { name: "Contarlo" }).click();
  await expect(page.getByRole("alert")).toHaveText("Falta elegir el hospital de la lista.");
  await fillReport(page, "Corral Moscoso", "Losartán 50");
  await expect(page.locator("h1")).toHaveText("Guardado en este navegador.");
  await page.reload();
  await page.goto("#/medicina/losartan-solido-oral-50-mg");
  await expect(page.getByText("Contaste que no había.")).toBeVisible();
});

test("con servidor, el aviso llega y se ve en otra pantalla abierta", async ({ page, browser }, info) => {
  test.skip(!process.env.BOTICA_URL, "hace falta docker compose con la muestra cargada");
  // La muestra trae dos avisos de esta pareja: el tercero la confirma y corrige en vivo la otra pantalla.
  const [hospital, medicine] = info.project.name === "telefono" ? ["Muestra Guaba", "Paracetamol 500"] : ["Muestra Capulí", "Paracetamol 500"];
  const other = await (await browser.newContext()).newPage();
  await other.goto(process.env.BOTICA_URL);
  await expect(other.locator(".casilleros li")).toHaveCount(24);
  await page.goto("#/avisar");
  await fillReport(page, hospital, medicine);
  await expect(page.locator("h1")).toHaveText("Gracias. Ya cuenta.");
  await expect(other.getByRole("listitem").filter({ hasText: hospital })).toContainText("3 de 3 personas no la encontraron.");
});
