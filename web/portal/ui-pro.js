/* Leo UI Pro — lightweight interaction layer. Visual/accessibility only; backend/API contract untouched. */
(function () {
  'use strict';
  const body = document.body;
  const reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  // Lock only the page viewport. Do not set body { position: fixed }:
  // fixed descendants containing their own scroll area can stop accepting
  // touch scrolling in some Android Chromium/WebView versions.
  let modalLockCount = 0;
  let lockedScrollY = 0;
  let previousScrollStyles = null;
  const root = document.documentElement;
  window.TRINEXModalScrollLock = Object.freeze({
    lock() {
      if (modalLockCount === 0) {
        lockedScrollY = window.scrollY || window.pageYOffset || 0;
        previousScrollStyles = {
          rootOverflow: root.style.overflow,
          rootOverscrollBehavior: root.style.overscrollBehavior,
          bodyOverflow: body.style.overflow,
          bodyOverscrollBehavior: body.style.overscrollBehavior,
        };
        root.style.overflow = 'hidden';
        root.style.overscrollBehavior = 'none';
        body.style.overflow = 'hidden';
        body.style.overscrollBehavior = 'none';
        body.classList.add('modal-scroll-locked');
      }
      modalLockCount += 1;
    },
    unlock() {
      if (modalLockCount === 0) return;
      modalLockCount -= 1;
      if (modalLockCount !== 0) return;
      if (previousScrollStyles) {
        root.style.overflow = previousScrollStyles.rootOverflow;
        root.style.overscrollBehavior = previousScrollStyles.rootOverscrollBehavior;
        body.style.overflow = previousScrollStyles.bodyOverflow;
        body.style.overscrollBehavior = previousScrollStyles.bodyOverscrollBehavior;
      }
      body.classList.remove('modal-scroll-locked');
      previousScrollStyles = null;
      // The page should remain at exactly the same position after the dialog closes.
      window.scrollTo(0, lockedScrollY);
    },
  });

  // One small ambient layer: transform/opacity animation only; no canvas and no pointer tracking.
  if (!reduce && !document.querySelector('.ui-ambient')) {
    const ambient = document.createElement('div');
    ambient.className = 'ui-ambient';
    ambient.setAttribute('aria-hidden', 'true');
    ambient.innerHTML = '<span class="ambient-core"></span><span class="ambient-node"></span>';
    body.appendChild(ambient);
  }

  // Scroll progress uses one passive listener and a tiny transform-only update.
  const progress = document.createElement('div');
  progress.className = 'ui-scroll-progress';
  progress.setAttribute('aria-hidden', 'true');
  body.appendChild(progress);

  let progressTick = false;
  function updateProgress() {
    if (progressTick) return;
    progressTick = true;
    requestAnimationFrame(function () {
      progressTick = false;
      const doc = document.documentElement;
      const max = doc.scrollHeight - doc.clientHeight;
      progress.style.transform = 'scaleX(' + (max > 0 ? Math.min(1, window.scrollY / max) : 0) + ')';
    });
  }
  window.addEventListener('scroll', updateProgress, { passive: true });
  window.addEventListener('resize', updateProgress, { passive: true });

  // Reveal only meaningful page-level blocks. Cards remain immediately available for faster scrolling.
  if (!reduce && 'IntersectionObserver' in window) {
    const selector = '.page-title-section, .page-header, .hero-content, section > h2, .notice-board > h2, .statistics-section > h2, .news-toolbar, .search-bar';
    const observer = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          entry.target.classList.add('is-visible');
          observer.unobserve(entry.target);
        }
      });
    }, { threshold: .06, rootMargin: '0px 0px -20px' });
    document.querySelectorAll(selector).forEach(function (el) {
      el.classList.add('ui-reveal');
      observer.observe(el);
    });
  }

  const current = (location.pathname.split('/').pop() || 'index.html').toLowerCase();
  document.querySelectorAll('#navMenu a[href]').forEach(function (a) {
    const href = (a.getAttribute('href') || '').split('#')[0].split('?')[0].split('/').pop().toLowerCase();
    if (href && href === current) {
      a.classList.add('active');
      a.setAttribute('aria-current', 'page');
    }
  });

  document.addEventListener('click', function (e) {
    const a = e.target.closest && e.target.closest('a[target="_blank"]');
    if (a) {
      const rel = new Set((a.getAttribute('rel') || '').split(/\s+/).filter(Boolean));
      rel.add('noopener');
      rel.add('noreferrer');
      a.setAttribute('rel', Array.from(rel).join(' '));
    }
  });

  const menuToggle = document.getElementById('menuToggle');
  const navMenu = document.getElementById('navMenu');
  if (menuToggle && navMenu) {
    const closeMenu = function () {
      navMenu.classList.remove('active');
      menuToggle.setAttribute('aria-expanded', 'false');
    };
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape') closeMenu();
    });
    navMenu.addEventListener('click', function (e) {
      if (e.target.closest('a')) closeMenu();
    });
  }

  requestAnimationFrame(updateProgress);
})();
