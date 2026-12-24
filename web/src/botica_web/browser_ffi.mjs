// Lo poco que Gleam no hace solo: el reloj, la dirección, el papel y las novedades en vivo.

const FIVE_HOURS = 5 * 3600 * 1000;

/** Número de día en Ecuador continental (UTC-5), esté donde esté el navegador. */
export const today = () => Math.floor((Date.now() - FIVE_HOURS) / 86_400_000);

export const hash = () => decodeURIComponent(location.hash.slice(1));

export const onHashChange = (dispatch) => {
  addEventListener("hashchange", () => dispatch(hash()));
};

export const setHash = (hash) => {
  location.hash = hash;
};

export const setTitle = (title) => {
  document.title = title;
};

/** Al cambiar de página, el lector de pantalla y el teclado empiezan por el título nuevo. */
export const goToHeading = () => {
  scrollTo(0, 0);
  document.querySelector("h1")?.focus({ preventScroll: true });
};

export const printPage = () => print();

export const copy = (text, done) => {
  const clipboard = navigator.clipboard;
  if (!clipboard) return done(false);
  clipboard.writeText(text).then(
    () => done(true),
    () => done(false),
  );
};

export const readLocal = (key) => {
  try {
    return localStorage.getItem(key) ?? "";
  } catch {
    return "";
  }
};

export const writeLocal = (key, value) => {
  try {
    localStorage.setItem(key, value);
  } catch {
    // Sin permiso para guardar, el aviso vive hasta que se cierre la página.
  }
};

/** Origen de la API: vacío si esta copia no tiene servidor. Se decide al construir la página. */
export const apiBase = () => {
  const configured = import.meta.env?.VITE_BOTICA_API ?? "";
  return configured === "/" ? location.origin : configured.replace(/\/$/, "");
};

export const listen = (url, onReport) => {
  const source = new EventSource(url);
  source.addEventListener("report", (event) => onReport(event.data));
};
