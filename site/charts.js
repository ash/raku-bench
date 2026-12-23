(function () {
  document.documentElement.className += ' js';
  var charts = document.querySelectorAll('.chart');
  for (var c = 0; c < charts.length; c++) {
    if (charts[c].className.indexOf('plot') >= 0) plot(charts[c]);
    else init(charts[c]);
  }

  // A chart of one run: the legend switches an engine off, and pointing at a
  // program (a row, a spoke, or the nearest dot) shows its numbers.
  function plot(chart) {
    var svg = chart.querySelector('.scroll > svg');
    if (!svg) return;
    var keys = chart.querySelectorAll('.key');
    for (var k = 0; k < keys.length; k++) {
      (function (key) {
        key.addEventListener('click', function () {
          var off = key.className === 'key';
          key.className = off ? 'key off' : 'key';
          key.setAttribute('aria-pressed', off ? 'false' : 'true');
          var name = key.getAttribute('data-name');
          var gs = svg.querySelectorAll('g.s');
          for (var i = 0; i < gs.length; i++) {
            if (gs[i].getAttribute('data-name') === name) gs[i].setAttribute('class', off ? 's off' : 's');
          }
        });
      })(keys[k]);
    }

    var tip = document.createElement('div');
    tip.className = 'tip';
    chart.appendChild(tip);
    var pts = svg.querySelectorAll('.pt');
    var now = null;

    function nearest(ev) {
      var m = svg.getScreenCTM().inverse(), best = null, least = 14;
      var x = ev.clientX * m.a + m.e, y = ev.clientY * m.d + m.f;
      for (var i = 0; i < pts.length; i++) {
        var d = Math.sqrt(Math.pow(pts[i].getAttribute('data-x') - x, 2) + Math.pow(pts[i].getAttribute('data-y') - y, 2));
        if (d < least) { least = d; best = pts[i]; }
      }
      return best;
    }

    function hide() {
      if (now) now.classList.remove('on');
      now = null;
      tip.style.display = 'none';
    }

    function show(ev) {
      var el = pts.length ? nearest(ev) : ev.target.closest('.spot');
      if (!el) return hide();
      if (el !== now) {
        if (now) now.classList.remove('on');
        now = el;
        el.classList.add('on');
        tip.textContent = '';
        var head = document.createElement('div');
        head.className = 'tip-d';
        head.textContent = el.getAttribute('data-title');
        tip.appendChild(head);
        el.getAttribute('data-vals').split('|').forEach(function (pair) {
          var at = pair.indexOf('='), row = document.createElement('div');
          row.className = 'tip-r';
          [['n', pair.slice(0, at)], ['v', pair.slice(at + 1)]].forEach(function (c) {
            var span = document.createElement('span');
            span.className = c[0];
            span.textContent = c[1];
            row.appendChild(span);
          });
          tip.appendChild(row);
        });
        tip.style.display = 'block';
      }
      var box = chart.getBoundingClientRect();
      var left = ev.clientX - box.left + 14, top = ev.clientY - box.top + 14;
      if (left + tip.offsetWidth > box.width - 6) left = Math.max(6, left - 28 - tip.offsetWidth);
      if (top + tip.offsetHeight > box.height - 6) top = Math.max(6, top - 28 - tip.offsetHeight);
      tip.style.left = left + 'px';
      tip.style.top = top + 'px';
    }

    svg.addEventListener('pointermove', show);
    svg.addEventListener('pointerdown', show);
    svg.addEventListener('pointerleave', hide);
  }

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
