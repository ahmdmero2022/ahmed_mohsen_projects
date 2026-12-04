/* EMH - Enterprise Mail Hub: small client helpers for the APEX app.
   Upload as Static Application File, reference in
   User Interface > JavaScript > File URLs:  #APP_FILES#emh-app#MIN#.js
   All business rules live in PL/SQL; this file only improves interaction. */
window.emh = window.emh || {};

(function (emh, $) {
  'use strict';

  /* Navigation bar: switch between the light and the dark theme. The choice is saved as the user's
     theme style (EMH_SET_THEME), so it follows them to every device. The class flips at once; the
     page then reloads so charts pick up the new colours. */
  emh.toggleTheme = function (style) {
    document.documentElement.classList.toggle('emh-dark', style === 'DARK');
    apex.server.process('EMH_SET_THEME', { x01: style }, { dataType: 'json' })
      .done(function () { window.location.reload(); });
  };

  /* Charts: every JET chart calls this as its Initialization JavaScript Function. The SQL names its
     colours in the light palette; here they are swapped for the current theme's chart tokens
     (--emh-chart-1 .. -4 in emh-theme.css), so the same chart reads well on light and dark pages.
     Area series get a translucent fill so one series never hides another. */
  emh.chartOptions = function (options) {
    var css = getComputedStyle(document.body);
    var tok = function (n) { return css.getPropertyValue('--emh-chart-' + n).trim(); };
    var map = { '#24439C': '1', '#2F56C4': '1', '#C9A227': '2', '#B3362F': '3', '#9DB1E8': '4' };
    var pick = function (c, dflt) { var k = map[String(c || '').toUpperCase()]; return k ? tok(k) : (c || dflt); };
    var area = options.type === 'area' || options.type === 'lineWithArea';
    options.dataFilter = function (data) {
      (data.series || []).forEach(function (s, i) {
        var key = map[String(s.color || '').toUpperCase()] || (i === 0 ? '1' : '2');
        s.color = tok(key);
        if (area) { s.areaColor = tok(key + '-fill') || s.color; s.borderColor = s.color; s.lineWidth = 2; }
        (s.items || []).forEach(function (it) { if (it && typeof it === 'object' && it.color) { it.color = pick(it.color, it.color); } });
      });
      return data;
    };
    return options;
  };

  /* Mailbox (page 2): clicking a mail row sets P2_MESSAGE_ID and refreshes
     the reading pane region (Static ID "reading"). Rows carry data-id. */
  emh.initMailbox = function () {
    $(document).on('click keydown', '.emh-mail-row', function (e) {
      if (e.type === 'keydown' && e.key !== 'Enter') { return; }
      var id = this.getAttribute('data-id');
      $('.emh-mail-row.is-selected').removeClass('is-selected');
      $(this).addClass('is-selected').removeClass('is-unread');
      apex.item('P2_MESSAGE_ID').setValue(id);
      apex.region('reading').refresh();
    });
  };

  /* Compose (page 4): debounce the server-side policy preview so it runs
     after the user pauses typing, not on every key. Triggered by a DA
     "Custom Event" named emhPolicyCheck on P4_SUBJECT/P4_BODY. */
  var timer;
  emh.schedulePolicyCheck = function () {
    clearTimeout(timer);
    timer = setTimeout(function () { $('body').trigger('emhPolicyCheck'); }, 600);
  };

  /* Show the outcome of send_message (SENT / PENDING_APPROVAL / BLOCKED)
     with the right tone after the modal closes. */
  emh.showOutcome = function (text, tone) {
    apex.message.clearErrors();
    if (tone === 'error') {
      apex.message.showErrors([{ type: 'error', location: 'page', message: text, unsafe: false }]);
    } else {
      apex.message.showPageSuccess(text);
    }
  };

  /* Keyboard shortcuts on the mailbox: c = compose, / = search. */
  emh.initShortcuts = function (composeUrl) {
    $(document).on('keydown', function (e) {
      if ($(e.target).is('input, textarea, select, [contenteditable]')) { return; }
      if (e.key === 'c' && composeUrl) { e.preventDefault(); apex.navigation.redirect(composeUrl); }
      if (e.key === '/') { e.preventDefault(); $('.a-FS-search input, .t-Form-searchField').first().focus(); }
    });
  };

  /* Attachment viewer (page 6): the arrow keys move to the previous and next attachment. In Arabic
     the page runs right to left, so the left arrow means "next" there. */
  $(document).on('keydown', function (e) {
    if (!document.querySelector('.emh-viewer') || e.altKey || e.ctrlKey || e.metaKey) { return; }
    if (/input|textarea|select/i.test((e.target && e.target.tagName) || '')) { return; }
    var rtl = document.documentElement.dir === 'rtl';
    var rel = e.key === 'ArrowRight' ? (rtl ? 'prev' : 'next') : e.key === 'ArrowLeft' ? (rtl ? 'next' : 'prev') : null;
    var link = rel && document.querySelector('a.emh-viewer__nav[rel="' + rel + '"]');
    if (link) { e.preventDefault(); window.location.href = link.href; }
  });
})(window.emh, apex.jQuery);
