/* Leaflet maps for the dashboard and the Live map page */
window.DMS = window.DMS || {};
(function () {
  "use strict";
  function esc(s) {
    return String(s == null ? "" : s).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }
  function shelterColor(s) {
    if (s.status === "Closed") return "#98a2b3";
    if (s.pct >= 95) return "#f04438";
    if (s.pct >= 85) return "#f79009";
    return "#12b76a";
  }

  DMS.drawMap = function (elementId, data, options) {
    options = options || {};
    var el = document.getElementById(elementId);
    if (!el || !window.L) {
      if (el) el.innerHTML = '<p style="padding:20px;color:var(--muted)">The map could not be loaded.</p>';
      return null;
    }
    var map = L.map(el, { scrollWheelZoom: !!options.scrollZoom, zoomControl: true })
      .setView([37.6, 37.6], options.zoom || 6);
    function tileUrl() {
      var dark = document.documentElement.getAttribute("data-theme") === "dark";
      return "https://{s}.basemaps.cartocdn.com/" + (dark ? "dark_all" : "rastertiles/voyager") + "/{z}/{x}/{y}{r}.png";
    }
    var tiles = L.tileLayer(tileUrl(), {
      maxZoom: 18, subdomains: "abcd",
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> &copy; <a href="https://carto.com/attributions">CARTO</a>'
    }).addTo(map);
    document.addEventListener("themechange", function () { tiles.setUrl(tileUrl()); });

    var bounds = [];
    var shelterLayer = L.layerGroup().addTo(map);
    var eventLayer = L.layerGroup().addTo(map);

    (data.shelters || []).forEach(function (s, i) {
      // shelters in the same province centre are spread a little so all are visible
      var lat = s.latitude + ((i % 3) - 1) * 0.04, lng = s.longitude + ((i % 2) ? 0.05 : -0.05);
      var m = L.circleMarker([lat, lng], {
        radius: 7, color: "#ffffff", weight: 2, fillColor: shelterColor(s), fillOpacity: 1
      }).bindPopup("<b>" + esc(s.name) + "</b>" + esc(s.place) + "<br>" +
        esc(s.current_occupancy) + " / " + esc(s.capacity) + " people (" + esc(s.pct) + "%)<br>Status: " + esc(s.status));
      m.addTo(shelterLayer);
      bounds.push([lat, lng]);
    });

    (data.events || []).forEach(function (e) {
      var isQuake = e.disaster_type === "Earthquake" || e.disaster_type === "Aftershock";
      var color = isQuake ? "#f04e23" : "#7a5af8";
      var radius = isQuake && e.magnitude ? Math.max(8, (e.magnitude - 5) * 12) : 12;
      // a soft pulse ring under the epicentre
      L.circleMarker([e.latitude, e.longitude], { radius: radius * 1.8, stroke: false, fillColor: color, fillOpacity: 0.12 })
        .addTo(eventLayer);
      L.circleMarker([e.latitude, e.longitude], {
        radius: radius, color: color, weight: 2, fillColor: color, fillOpacity: 0.35
      }).bindPopup("<b>" + esc(e.title) + "</b>" + esc(e.place) + "<br>" + esc(e.started_at) +
        (e.magnitude ? "<br>Magnitude: Mw " + esc(e.magnitude) : "") +
        "<br>Status: " + esc(e.status) + " · Victims: " + esc(e.victims))
        .addTo(eventLayer);
      bounds.push([e.latitude, e.longitude]);
    });

    if (bounds.length && options.fit !== false) map.fitBounds(bounds, { padding: [24, 24], maxZoom: 8 });
    if (options.layers) {
      L.control.layers(null, { "Epicentres": eventLayer, "Shelters": shelterLayer }, { collapsed: false }).addTo(map);
    }
    setTimeout(function () { map.invalidateSize(); }, 200);
    return map;
  };
})();
