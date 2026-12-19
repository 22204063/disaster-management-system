/* Disaster Management System - interface behaviour (no external libraries) */
(function () {
  "use strict";

  /* ---------- theme (light / dark), remembered in this browser ---------- */
  function storedTheme() {
    try { return localStorage.getItem("dms-theme"); } catch (e) { return null; }
  }
  function applyTheme(theme) {
    document.documentElement.setAttribute("data-theme", theme);
    try { localStorage.setItem("dms-theme", theme); } catch (e) { /* storage blocked */ }
    document.querySelectorAll("[data-theme-icon]").forEach(function (el) {
      el.hidden = el.getAttribute("data-theme-icon") !== theme;
    });
    document.dispatchEvent(new CustomEvent("themechange", { detail: theme }));
  }
  var initial = storedTheme() ||
    (window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
  applyTheme(initial);

  document.addEventListener("click", function (e) {
    var t = e.target.closest("[data-action]");
    if (!t) return;
    var action = t.getAttribute("data-action");
    if (action === "toggle-theme") {
      applyTheme(document.documentElement.getAttribute("data-theme") === "dark" ? "light" : "dark");
    } else if (action === "toggle-nav") {
      document.body.classList.toggle("nav-open");
    } else if (action === "print") {
      window.print();
    } else if (action === "export-csv") {
      exportCsv(document.getElementById(t.getAttribute("data-table")), t.getAttribute("data-filename") || "export.csv");
    } else if (action === "toggle-password") {
      var field = document.getElementById(t.getAttribute("data-target"));
      if (field) {
        var show = field.type === "password";
        field.type = show ? "text" : "password";
        t.textContent = show ? "Hide" : "Show";
        t.setAttribute("aria-pressed", show ? "true" : "false");
        t.setAttribute("aria-label", show ? "Hide password" : "Show password");
        field.focus();
      }
    } else if (action === "close-toast") {
      hideToast(t.closest(".toast"));
    }
  });

  /* ---------- Caps Lock warning on password fields ---------- */
  document.querySelectorAll("input[data-capslock]").forEach(function (input) {
    var warning = input.closest(".field") && input.closest(".field").querySelector(".caps-warning");
    if (!warning) return;
    function check(e) {
      if (e.getModifierState) warning.hidden = !e.getModifierState("CapsLock");
    }
    input.addEventListener("keydown", check);
    input.addEventListener("keyup", check);
    input.addEventListener("blur", function () { warning.hidden = true; });
  });

  /* ---------- toasts: success/info disappear by themselves ---------- */
  function hideToast(el) {
    if (!el) return;
    el.classList.add("hide");
    setTimeout(function () { el.remove(); }, 300);
  }
  document.querySelectorAll(".toast[data-autohide]").forEach(function (el) {
    setTimeout(function () { hideToast(el); }, 5500);
  });

  /* ---------- confirmation dialog for dangerous forms ---------- */
  var dialog = document.getElementById("confirm-dialog");
  var pendingForm = null;
  document.addEventListener("submit", function (e) {
    var form = e.target;
    if (!form.hasAttribute("data-confirm") || form.dataset.confirmed === "1") return;
    e.preventDefault();
    if (!dialog || typeof dialog.showModal !== "function") {
      if (window.confirm(form.getAttribute("data-confirm"))) { form.dataset.confirmed = "1"; form.submit(); }
      return;
    }
    pendingForm = form;
    dialog.querySelector("[data-confirm-title]").textContent = form.getAttribute("data-confirm-title") || "Are you sure?";
    dialog.querySelector("[data-confirm-text]").textContent = form.getAttribute("data-confirm");
    var ok = dialog.querySelector("[data-confirm-ok]");
    ok.textContent = form.getAttribute("data-confirm-button") || "Confirm";
    dialog.showModal();
  });
  if (dialog) {
    dialog.addEventListener("close", function () {
      if (dialog.returnValue === "ok" && pendingForm) {
        pendingForm.dataset.confirmed = "1";
        pendingForm.submit();
      }
      pendingForm = null;
    });
  }

  /* ---------- table search ---------- */
  document.querySelectorAll("[data-search-table]").forEach(function (input) {
    var table = document.getElementById(input.getAttribute("data-search-table"));
    var counter = document.querySelector("[data-count-for='" + table.id + "']");
    input.addEventListener("input", function () {
      var q = input.value.trim().toLocaleLowerCase();
      var shown = 0;
      table.querySelectorAll("tbody tr[data-row]").forEach(function (row) {
        var match = row.textContent.toLocaleLowerCase().indexOf(q) !== -1;
        row.hidden = !match;
        if (match) shown++;
      });
      if (counter) counter.textContent = shown + (shown === 1 ? " record" : " records");
    });
  });

  /* ---------- sortable tables: click a column header ---------- */
  document.querySelectorAll("table[data-sortable]").forEach(function (table) {
    table.querySelectorAll("thead th.sortable").forEach(function (th, index) {
      th.setAttribute("tabindex", "0");
      function sort() {
        var asc = th.getAttribute("aria-sort") !== "ascending";
        table.querySelectorAll("thead th").forEach(function (h) { h.removeAttribute("aria-sort"); });
        th.setAttribute("aria-sort", asc ? "ascending" : "descending");
        var col = Array.prototype.indexOf.call(th.parentNode.children, th);
        var body = table.tBodies[0];
        var rows = Array.prototype.slice.call(body.querySelectorAll("tr[data-row]"));
        rows.sort(function (a, b) {
          var x = a.children[col].getAttribute("data-sort") || "";
          var y = b.children[col].getAttribute("data-sort") || "";
          var nx = parseFloat(x), ny = parseFloat(y);
          var bothNum = x !== "" && y !== "" && !isNaN(nx) && !isNaN(ny) && /^-?[\d.]+$/.test(x) && /^-?[\d.]+$/.test(y);
          var r = bothNum ? nx - ny : x.localeCompare(y, undefined, { numeric: true, sensitivity: "base" });
          return asc ? r : -r;
        });
        rows.forEach(function (r) { body.appendChild(r); });
      }
      th.addEventListener("click", sort);
      th.addEventListener("keydown", function (e) { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); sort(); } });
    });
  });

  /* ---------- CSV export of a table (visible rows) ---------- */
  function exportCsv(table, filename) {
    if (!table) return;
    var lines = [];
    var heads = Array.prototype.map.call(table.querySelectorAll("thead th:not(.no-export)"), function (th) {
      return th.getAttribute("data-label") || th.textContent.trim();
    });
    lines.push(heads);
    table.querySelectorAll("tbody tr").forEach(function (row) {
      if (row.hidden || !row.hasAttribute("data-row")) return;
      var cells = Array.prototype.filter.call(row.children, function (td) { return !td.classList.contains("no-export"); });
      lines.push(cells.map(function (td) { return (td.getAttribute("data-export") || td.textContent).trim().replace(/\s+/g, " "); }));
    });
    var csv = lines.map(function (cols) {
      return cols.map(function (v) {
        v = String(v);
        if (/^[=+\-@]/.test(v)) v = "'" + v;            // avoid formulas in Excel
        return /[",\n]/.test(v) ? '"' + v.replace(/"/g, '""') + '"' : v;
      }).join(",");
    }).join("\r\n");
    var blob = new Blob(["﻿" + csv], { type: "text/csv;charset=utf-8" });
    var a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  }

  /* ---------- simple required-field hint before submitting ---------- */
  document.querySelectorAll("form[data-validate]").forEach(function (form) {
    form.addEventListener("submit", function (e) {
      var firstBad = null;
      form.querySelectorAll("[data-required]").forEach(function (el) {
        var bad = !String(el.value || "").trim();
        el.classList.toggle("invalid", bad);
        if (bad && !firstBad) firstBad = el;
      });
      if (firstBad) { e.preventDefault(); e.stopImmediatePropagation(); firstBad.focus(); }
    }, true);
  });
})();
