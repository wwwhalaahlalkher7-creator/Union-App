/* Local SVG icon adapter. Keeps current page templates compatible without remote icon fonts. */
(function () {
  'use strict';
  const iconMap = {"arrow-right":"arrow-right","arrow-up":"arrow-up","award":"award","bars":"bars","bell":"bell","book":"book","book-bookmark":"book-open","building-columns":"landmark","bullhorn":"bullhorn","calendar":"calendar","camera":"camera","camera-retro":"camera-retro","check":"check","check-circle":"check-circle","chevron-down":"chevron-down","chevron-left":"chevron-left","chevron-right":"chevron-right","circle-check":"check-circle","circle-exclamation":"exclamation-circle","circle-notch":"circle-notch","circle-play":"play-circle","clock":"clock","clock-rotate-left":"history","compass-drafting":"compass","download":"download","envelope-open-text":"envelope-open-text","expand":"expand","eye":"eye","file-arrow-down":"file-download","file-pdf":"file-pdf","file-zipper":"file-archive","filter":"filter","fire":"fire","folder-open":"folder-open","gears":"cogs","graduation-cap":"graduation-cap","handshake":"handshake","hourglass-end":"hourglass-end","hourglass-start":"hourglass-start","landmark":"landmark","laptop-code":"laptop-code","layer-group":"layer-group","lightbulb":"lightbulb","link":"link","list-check":"tasks","location-dot":"map-marker","magnifying-glass":"search","masks-theater":"theater-masks","microchip":"microchip","newspaper":"newspaper","rotate-right":"redo","search":"search","share-nodes":"share-alt","star":"star","thumbtack":"thumbtack","times":"times","triangle-exclamation":"exclamation-triangle","trophy":"trophy","up-right-from-square":"external-link-alt","user":"user","users-gear":"users-cog","wallet":"wallet","wave-square":"wave-square","whatsapp":"whatsapp","xmark":"times"};
  const spriteUrl = '/icons.svg#';
  const svgNs = 'http://www.w3.org/2000/svg';

  function replaceIcon(element) {
    if (!(element instanceof Element) || element.matches('svg.site-icon')) return;
    const classes = Array.from(element.classList || []);
    const requested = classes.find((name) => name.startsWith('fa-') && name !== 'fa-spin');
    if (!requested) return;

    const slug = requested.slice(3);
    const symbol = iconMap[slug] || (slug === 'circle' ? 'circle' : null);
    if (!symbol) return;

    const svg = document.createElementNS(svgNs, 'svg');
    svg.classList.add('site-icon');
    classes.forEach((className) => svg.classList.add(className));
    svg.setAttribute('focusable', 'false');
    if (element.hasAttribute('aria-label')) {
      svg.setAttribute('role', 'img');
      svg.setAttribute('aria-label', element.getAttribute('aria-label'));
    } else {
      svg.setAttribute('aria-hidden', element.getAttribute('aria-hidden') || 'true');
    }
    for (const attribute of ['title', 'style', 'dir']) {
      if (element.hasAttribute(attribute)) svg.setAttribute(attribute, element.getAttribute(attribute));
    }

    const use = document.createElementNS(svgNs, 'use');
    use.setAttribute('href', spriteUrl + encodeURIComponent(symbol));
    use.setAttribute('width', '100%');
    use.setAttribute('height', '100%');
    use.setAttributeNS('http://www.w3.org/1999/xlink', 'xlink:href', spriteUrl + encodeURIComponent(symbol));
    svg.appendChild(use);
    element.replaceWith(svg);
  }

  function scan(node) {
    if (!(node instanceof Element)) return;
    if (node.matches('i[class*="fa-"]')) replaceIcon(node);
    node.querySelectorAll('i[class*="fa-"]').forEach(replaceIcon);
  }

  // Initial document icons, then future icons inserted by page render functions.
  document.addEventListener('DOMContentLoaded', () => scan(document.documentElement), { once: true });
  if (document.documentElement) {
    const observer = new MutationObserver((records) => {
      for (const record of records) record.addedNodes.forEach(scan);
    });
    observer.observe(document.documentElement, { childList: true, subtree: true });
  }
})();
