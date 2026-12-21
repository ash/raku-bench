(function () {
  document.documentElement.className += ' js';
  var charts = document.querySelectorAll('.chart');
  for (var c = 0; c < charts.length; c++) init(charts[c]);

  function init(chart) {
    var svg = chart.querySelector('svg');
    if (!svg) return;
    var groups = svg.querySelectorAll('g.s');
    var keys = chart.querySelectorAll('.key');
    if (!groups.length || !keys.length) return;

    var dates = (svg.getAttribute('data-dates') || '').split('|');
    var unit = svg.getAttribute('data-unit') || '';
    var padl = +svg.getAttribute('data-padl');
    var padr = +svg.getAttribute('data-padr');
    var vbw = +svg.getAttribute('data-w');
    var n = dates.length;

    var marks = {};
    var mnodes = svg.querySelectorAll('g.mark');
    for (var m = 0; m < mnodes.length; m++) {
      marks[mnodes[m].getAttribute('data-i')] = mnodes[m].getAttribute('data-text');
    }

    var titles = svg.querySelectorAll('title');
    for (var t = titles.length - 1; t >= 0; t--) titles[t].parentNode.removeChild(titles[t]);

    var guide = svg.querySelector('.guide');
    var hit = svg.querySelector('.hit');
    var tip = document.createElement('div');
    tip.className = 'tip';
    chart.appendChild(tip);
    var shown = -1;

    function isOff(g) { return g.getAttribute('class').indexOf('off') >= 0; }

    function setOn(key, g, on) {
      g.setAttribute('class', on ? 's' : 's off');
      key.className = on ? 'key' : 'key off';
      key.setAttribute('aria-pressed', on ? 'true' : 'false');
    }

    for (var k = 0; k < keys.length; k++) {
      (function (key, g) {
        key.addEventListener('click', function () {
          setOn(key, g, isOff(g));
          if (shown >= 0) show(shown);
        });
      })(keys[k], groups[k]);
    }
    var acts = chart.querySelectorAll('.mini');
    for (var a = 0; a < acts.length; a++) {
      (function (btn) {
        btn.addEventListener('click', function () {
          var on = btn.getAttribute('data-act') === 'all';
          for (var i = 0; i < groups.length; i++) setOn(keys[i], groups[i], on);
          if (shown >= 0) show(shown);
        });
      })(acts[a]);
    }

    function xOf(i) {
      return n === 1 ? (vbw + padl - padr) / 2 : padl + (vbw - padl - padr) * i / (n - 1);
    }

    function show(i) {
      shown = i;
      guide.setAttribute('x1', xOf(i));
      guide.setAttribute('x2', xOf(i));
      guide.style.display = '';

      var rows = [];
      for (var s = 0; s < groups.length; s++) {
        var live = !isOff(groups[s]);
        var dots = groups[s].querySelectorAll('circle');
        for (var q = 0; q < dots.length; q++) {
          var here = +dots[q].getAttribute('data-i') === i;
          dots[q].setAttribute('r', here && live ? '4.5' : '2.6');
        }
        if (!live) continue;
        var dot = groups[s].querySelector('circle[data-i="' + i + '"]');
        rows.push({
          name: groups[s].getAttribute('data-name'),
          color: groups[s].getAttribute('data-color'),
          v: dot ? dot.getAttribute('data-v') : null
        });
      }
      // biggest first: on a sixteen-kernel chart the ranking IS the reading
      rows.sort(function (a, b) {
        if (a.v === null) return 1;
        if (b.v === null) return -1;
        return parseFloat(b.v) - parseFloat(a.v);
      });

      var html = '<div class="tip-d">' + dates[i] +
                 (marks[i] ? ' <em>' + marks[i] + '</em>' : '') + '</div>';
      for (var r = 0; r < rows.length; r++) {
        html += '<div class="tip-r"><span class="swatch" style="background:' + rows[r].color +
                '"></span><span class="n">' + rows[r].name + '</span><span class="v">' +
                (rows[r].v === null ? '–' : rows[r].v + unit) + '</span></div>';
      }
      tip.innerHTML = html;
      tip.style.display = 'block';

      // the panel sits on whichever side of the crosshair has room for it
      var box = chart.getBoundingClientRect();
      var sbox = svg.getBoundingClientRect();
      var px = sbox.left - box.left + xOf(i) * sbox.width / vbw;
      var left = px + 12;
      if (left + tip.offsetWidth > box.width - 6) left = px - 12 - tip.offsetWidth;
      if (left < 6) left = 6;
      tip.style.left = left + 'px';
    }

    function hide() {
      shown = -1;
      tip.style.display = 'none';
      guide.style.display = 'none';
      var dots = svg.querySelectorAll('circle');
      for (var q = 0; q < dots.length; q++) dots[q].setAttribute('r', '2.6');
    }

    function at(ev) {
      if (n === 1) return 0;
      var r = svg.getBoundingClientRect();
      var x = (ev.clientX - r.left) * vbw / r.width;
      var i = Math.round((x - padl) / ((vbw - padl - padr) / (n - 1)));
      return Math.max(0, Math.min(n - 1, i));
    }

    hit.addEventListener('pointermove', function (ev) { show(at(ev)); });
    hit.addEventListener('pointerdown', function (ev) { show(at(ev)); });
    svg.addEventListener('pointerleave', hide);
  }
})();
