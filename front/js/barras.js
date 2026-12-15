// front/js/barras.js
// Pantalla de barras: alta, corte y quien puede trabajar en cada una.
//
// Criterio de toda la pantalla: en una noche de boliche pasan cosas que
// nadie planeo. Se corta una barra, alguien cubre dos, entra un refuerzo.
// Entonces nada de esto pide confirmaciones ni bloquea: se guarda al toque
// y todo se puede deshacer en el mismo lugar donde se hizo.

import {
  listarBarrasTodas, crearBarra, editarBarra,
  cambiarEstadoBarra, asignarCajeros,
} from "./api.js";
import { exigirSesion } from "./sesion.js";
import { navbar } from "../componentes/navbar.js";

// Solo admin. Un cajero que escriba la direccion a mano va a parar a cobrar,
// y ademas el navbar ni le muestra el link.
const sesion = exigirSesion(["admin"]);

const $ = (id) => document.getElementById(id);

document.querySelector("#nav").innerHTML = navbar("barras.html", "", sesion);

// Los nombres los escribe el local, asi que se escapan antes de usar innerHTML
const esc = (t) => String(t ?? "")
  .replace(/&/g, "&amp;").replace(/</g, "&lt;")
  .replace(/>/g, "&gt;").replace(/"/g, "&quot;");

// Este archivo no guarda nada por su cuenta: despues de cada cambio vuelve a
// pedir la lista, asi la pantalla siempre muestra lo que dice la base.
let barras = [];
let usuarios = [];

function mostrarOk(texto) {
  $("mensajeError").hidden = true;
  $("mensajeOk").textContent = texto;
  $("mensajeOk").hidden = false;
}

function mostrarError(texto) {
  $("mensajeOk").hidden = true;
  $("mensajeError").textContent = texto;
  $("mensajeError").hidden = false;
}

// ----------------------------------------------------------------- PINTAR

function tarjetaBarra(b) {
  const anotados = usuarios.filter((u) => u.barras.includes(b.id));

  const casillas = usuarios.map((u) => `
    <label class="chk">
      <input type="checkbox" data-accion="cajero" data-usuario-id="${u.id}"
             ${u.barras.includes(b.id) ? "checked" : ""}>
      <span>${esc(u.nombre)}</span>
    </label>`).join("");

  return `
    <article class="card barra-card${b.activa ? "" : " is-cortada"}" data-barra-id="${b.id}">

      <div class="barra-head">
        <div class="field">
          <label class="label" for="n-${b.id}">Nombre</label>
          <input class="input" type="text" id="n-${b.id}" maxlength="50"
                 value="${esc(b.nombre)}" data-campo="nombre" autocomplete="off">
        </div>
        <div class="field barra-tipo">
          <label class="label" for="t-${b.id}">Tipo</label>
          <select class="input" id="t-${b.id}" data-campo="tipo">
            <option value="general" ${b.tipo === "general" ? "selected" : ""}>General</option>
            <option value="vip"     ${b.tipo === "vip"     ? "selected" : ""}>VIP</option>
          </select>
        </div>
        <button type="button" class="btn btn-ghost" data-accion="guardar">Guardar</button>
      </div>

      <div class="barra-datos">
        ${b.activa
          ? `<span class="badge badge-ok">Activa</span>`
          : `<span class="badge badge-danger">Cortada</span>`}
        ${b.cajas_abiertas > 0
          ? `<span class="badge badge-warn">Caja abierta</span>`
          : `<span class="tag">Sin caja abierta</span>`}
        <span class="tag">${b.productos} producto${b.productos === 1 ? "" : "s"}</span>
      </div>

      <div class="barra-cajeros">
        <div class="label">Qué cajeros pueden trabajar acá</div>
        <div class="cajeros-lista">${casillas}</div>
        <p class="hint">${anotados.length === 0
          ? "Ningún cajero anotado: <strong>cualquiera</strong> puede abrirle caja."
          : `Solo ${anotados.map((a) => `<strong>${esc(a.nombre)}</strong>`).join(", ")}.`}
          Los administradores abren cualquier barra, estén anotados o no.</p>
      </div>

      <div class="barra-pie">
        <button type="button" class="btn btn-sm ${b.activa ? "btn-danger" : "btn-ghost"}"
                data-accion="estado">
          ${b.activa ? "Cortar barra" : "Reabrir barra"}
        </button>
      </div>

    </article>`;
}

function pintar() {
  $("lista-barras").innerHTML = barras.length
    ? barras.map(tarjetaBarra).join("")
    : `<p class="vacio">Todavía no hay barras cargadas. Creá la primera acá arriba.</p>`;
}

async function refrescar() {
  const datos = await listarBarrasTodas();
  barras = datos.barras;
  usuarios = datos.usuarios;
  pintar();
}

// ------------------------------------------------------------------ ALTA

$("form-nueva").addEventListener("submit", async (e) => {
  e.preventDefault();

  const nombre = $("nuevo-nombre").value.trim();
  if (!nombre) {
    mostrarError("Ponele un nombre a la barra");
    $("nuevo-nombre").focus();
    return;
  }

  const boton = $("btn-crear");
  boton.disabled = true;

  try {
    await crearBarra({ nombre, tipo: $("nuevo-tipo").value });
    mostrarOk(`Barra "${nombre}" creada. Ya se le puede abrir caja.`);
    $("nuevo-nombre").value = "";
    $("nuevo-nombre").focus(); // encadenar altas sin tener que volver con el mouse
    await refrescar();
  } catch (err) {
    // El nombre tipeado NO se borra: si el error fue "ya existe una barra con
    // ese nombre", lo que hace falta es corregirlo, no escribirlo de nuevo.
    mostrarError(err.message);
  } finally {
    boton.disabled = false;
  }
});

// ------------------------------------------------- ACCIONES DE CADA BARRA
// Las tarjetas se vuelven a pintar en cada refresco, asi que un solo oyente
// en el contenedor en vez de uno por boton (delegacion de eventos).

$("lista-barras").addEventListener("click", async (e) => {
  const boton = e.target.closest("[data-accion]");
  if (!boton || boton.tagName !== "BUTTON") return;

  const tarjeta = boton.closest(".barra-card");
  const id = Number(tarjeta.dataset.barraId);
  const barra = barras.find((b) => b.id === id);
  boton.disabled = true;

  try {
    if (boton.dataset.accion === "guardar") {
      const nombre = tarjeta.querySelector('[data-campo="nombre"]').value.trim();
      const tipo = tarjeta.querySelector('[data-campo="tipo"]').value;
      await editarBarra(id, { nombre, tipo });
      mostrarOk(`Barra guardada como "${nombre}".`);
      await refrescar();
    }

    if (boton.dataset.accion === "estado") {
      const activa = !barra.activa;
      await cambiarEstadoBarra(id, activa);

      // Cortar una barra no cierra su caja. Si quedo una abierta hay que
      // decirlo, porque la plata sigue ahi esperando que alguien la cuente.
      if (!activa) {
        mostrarOk(barra.cajas_abiertas > 0
          ? `"${barra.nombre}" cortada. No se le pueden abrir cajas nuevas, pero la que tiene abierta sigue andando hasta que la cierren.`
          : `"${barra.nombre}" cortada. No se le pueden abrir cajas nuevas. Se reabre con un click.`);
      } else {
        mostrarOk(`"${barra.nombre}" volvió a estar activa.`);
      }
      await refrescar();
    }
  } catch (err) {
    mostrarError(err.message);
    await refrescar(); // la pantalla vuelve a lo que dice la base
  }
});

// Las casillas se guardan al toque, sin boton de confirmar: si alguien tiene
// que cubrir otra barra a las cuatro de la manana, es un click y listo.
$("lista-barras").addEventListener("change", async (e) => {
  const casilla = e.target.closest('[data-accion="cajero"]');
  if (!casilla) return;

  const tarjeta = casilla.closest(".barra-card");
  const id = Number(tarjeta.dataset.barraId);
  const barra = barras.find((b) => b.id === id);

  // Se manda la lista completa de la tarjeta, no el que se toco: asi lo que
  // queda guardado es exactamente lo que se ve en pantalla.
  const elegidos = [...tarjeta.querySelectorAll('[data-accion="cajero"]:checked')]
    .map((c) => Number(c.dataset.usuarioId));

  try {
    await asignarCajeros(id, elegidos);
    mostrarOk(elegidos.length === 0
      ? `"${barra.nombre}" quedó libre: cualquiera puede abrirle caja.`
      : `En "${barra.nombre}" trabajan ${elegidos.length} persona${elegidos.length === 1 ? "" : "s"}.`);
    await refrescar();
  } catch (err) {
    mostrarError(err.message);
    await refrescar();
  }
});

refrescar().catch((err) => mostrarError(err.message));
