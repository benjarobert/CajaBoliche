// front/componentes/navbar.js
// Barra de navegacion comun a las tres paginas.
// Componente puro: recibe datos y devuelve el HTML como texto.
// Al vivir en un solo archivo, si cambia un link cambia en las tres paginas.

const PAGINAS = [
  {
    href: "index.html",
    texto: "Cobrar",
    icono:
      '<circle cx="8" cy="21" r="1"></circle><circle cx="19" cy="21" r="1"></circle>' +
      '<path d="M2.05 2.05h2l2.66 12.42a2 2 0 0 0 2 1.58h9.78a2 2 0 0 0 1.95-1.57l1.65-7.43H5.12"></path>',
  },
  {
    href: "tablero.html",
    texto: "Tablero",
    icono:
      '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"></path>',
  },
  {
    href: "estadisticas.html",
    texto: "Estadísticas",
    icono:
      '<path d="M3 3v18h18"></path><path d="M18 17V9"></path>' +
      '<path d="M13 17V5"></path><path d="M8 17v-3"></path>',
  },
];

// Los nombres salen de la base, asi que se escapan antes de meterlos en el
// HTML: si alguna vez un usuario se llamara <script>, no tiene que ejecutarse.
const esc = (t) => String(t ?? "")
  .replace(/&/g, "&amp;").replace(/</g, "&lt;")
  .replace(/>/g, "&gt;").replace(/"/g, "&quot;");

// Barras es solo para el admin: el cajero ni siquiera ve el link.
const PAGINA_BARRAS = {
  href: "barras.html",
  texto: "Barras",
  icono:
    '<rect x="3" y="4" width="18" height="6" rx="2"></rect>' +
    '<rect x="3" y="14" width="18" height="6" rx="2"></rect>',
};

// activa: el href de la pagina actual, por ejemplo "index.html".
// derecha: HTML opcional para el sector derecho (el selector de caja, por ejemplo).
// sesion: quien esta usando el sistema, para mostrarlo y poder salir.
export function navbar(activa, derecha = "", sesion = null) {
  const paginas = sesion && sesion.rol === "admin"
    ? [...PAGINAS, PAGINA_BARRAS]
    : PAGINAS;

  const links = paginas.map((p) => {
    const esActiva = p.href === activa;
    return `
      <a class="nav-link${esActiva ? " is-active" : ""}"
         href="${p.href}"
         ${esActiva ? 'aria-current="page"' : ""}>
        <svg class="i i-sm" viewBox="0 0 24 24" aria-hidden="true">${p.icono}</svg>${p.texto}
      </a>`;
  }).join("");

  // Quien entro y como salir. Sin sesion (no deberia pasar en estas tres
  // paginas) simplemente no se pinta nada.
  const usuario = sesion
    ? `<span class="nav-user" title="${esc(sesion.barra)}">
         <strong>${esc(sesion.nombre)}</strong>
         <span class="tag">${esc(sesion.rol)}</span>
       </span>
       <button type="button" class="btn btn-ghost btn-sm" id="btnSalir">Salir</button>`
    : "";

  return `
    <header class="nav">
      <div class="nav-left">
        <div class="brand">NOCTURNA<span class="brand-sub">POS</span></div>
        <nav class="nav-links" aria-label="Secciones">${links}</nav>
      </div>
      <div class="nav-right">${derecha}${usuario}</div>
    </header>`;
}
