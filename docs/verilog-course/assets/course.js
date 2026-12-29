/* VoiceBridge 2026 — Interactive Verilog Course Engine
 * Handles: theme toggle, synced localStorage completion with VERILOG_BRAINSTORM_MAP.html,
 * mobile sidebar drawer, reading progress bar, interactive Verilog source code viewer &
 * line-range jump highlighting, copy-to-clipboard, and self-check quiz grading.
 */
(function () {
  const PROGRESS_KEY = "vb2026_verilog_course_done_v1";
  const THEME_KEY = "vb2026_verilog_course_theme_v1";
  const TOTAL_LESSONS = 13;

  function loadDone() {
    try {
      const raw = localStorage.getItem(PROGRESS_KEY);
      if (!raw) return new Set();
      const arr = JSON.parse(raw);
      return new Set(Array.isArray(arr) ? arr : []);
    } catch (_) {
      return new Set();
    }
  }

  function saveDone(set) {
    try {
      localStorage.setItem(PROGRESS_KEY, JSON.stringify([...set]));
    } catch (_) {
      /* ignore file:// privacy restrictions */
    }
  }

  function applyTheme(theme) {
    document.documentElement.setAttribute("data-theme", theme);
    const btn = document.getElementById("themeToggleBtn");
    if (btn) {
      btn.textContent = theme === "dark" ? "Chế độ Sáng" : "Chế độ Tối";
      btn.setAttribute("aria-pressed", String(theme === "dark"));
    }
    try {
      localStorage.setItem(THEME_KEY, theme);
    } catch (_) {}
  }

  function initTheme() {
    let saved = "light";
    try {
      const t = localStorage.getItem(THEME_KEY);
      if (t === "dark" || t === "light") saved = t;
    } catch (_) {}
    applyTheme(saved);

    const btn = document.getElementById("themeToggleBtn");
    if (btn) {
      btn.addEventListener("click", () => {
        const cur = document.documentElement.getAttribute("data-theme") || "light";
        applyTheme(cur === "dark" ? "light" : "dark");
      });
    }
  }

  function syncProgressUI() {
    const done = loadDone();
    const count = done.size;
    const pct = Math.round((count / TOTAL_LESSONS) * 100);

    const textEl = document.getElementById("sidebarProgressText");
    const fillEl = document.getElementById("sidebarProgressFill");
    if (textEl) textEl.textContent = `${count} / ${TOTAL_LESSONS} (${pct}%)`;
    if (fillEl) fillEl.style.width = `${pct}%`;

    const hubText = document.getElementById("hubProgressText");
    const hubFill = document.getElementById("hubProgressFill");
    if (hubText) hubText.textContent = `Đã hoàn thành ${count} / ${TOTAL_LESSONS} bài (${pct}%)`;
    if (hubFill) hubFill.style.width = `${pct}%`;

    document.querySelectorAll("[data-lesson-id]").forEach((el) => {
      const lid = el.getAttribute("data-lesson-id");
      const isDone = done.has(lid);
      el.classList.toggle("is-done", isDone);
    });

    const lessonId = document.body.getAttribute("data-current-lesson");
    const toggleBtn = document.getElementById("toggleDoneBtn");
    if (lessonId && toggleBtn) {
      const isDone = done.has(lessonId);
      toggleBtn.classList.toggle("btn-done", isDone);
      toggleBtn.setAttribute("aria-pressed", String(isDone));
      toggleBtn.textContent = isDone ? "Đã hoàn thành bài này (Bỏ tích)" : "Đánh dấu đã học xong";
    }
  }

  function initDoneButton() {
    const lessonId = document.body.getAttribute("data-current-lesson");
    const toggleBtn = document.getElementById("toggleDoneBtn");
    if (!lessonId || !toggleBtn) return;

    toggleBtn.addEventListener("click", () => {
      const done = loadDone();
      if (done.has(lessonId)) done.delete(lessonId);
      else done.add(lessonId);
      saveDone(done);
      syncProgressUI();
    });
  }

  function initMobileDrawer() {
    const btn = document.getElementById("mobileMenuBtn");
    const sidebar = document.getElementById("courseSidebar");
    const backdrop = document.getElementById("sidebarBackdrop");
    if (!btn || !sidebar || !backdrop) return;

    function setOpen(open) {
      sidebar.classList.toggle("open", open);
      backdrop.classList.toggle("open", open);
      btn.setAttribute("aria-expanded", String(open));
      if (!open) btn.focus();
    }

    btn.addEventListener("click", () => {
      setOpen(!sidebar.classList.contains("open"));
    });
    backdrop.addEventListener("click", () => setOpen(false));
    window.addEventListener("keydown", (ev) => {
      if (ev.key === "Escape" && sidebar.classList.contains("open")) {
        setOpen(false);
      }
    });
  }

  function initReadingProgress() {
    const bar = document.getElementById("readProgress");
    if (!bar) return;
    function update() {
      const doc = document.documentElement;
      const max = doc.scrollHeight - doc.clientHeight;
      const pct = max > 0 ? Math.min(100, Math.max(0, (window.scrollY / max) * 100)) : 0;
      bar.style.width = `${pct.toFixed(1)}%`;
    }
    window.addEventListener("scroll", update, { passive: true });
    update();
  }

  function initCodeCopyButtons() {
    document.querySelectorAll(".code-copy-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        const wrap = btn.closest(".code-block-wrap");
        const pre = wrap ? wrap.querySelector("pre") : null;
        if (!pre) return;
        const text = pre.textContent || "";
        const finish = (ok) => {
          const prev = btn.textContent;
          btn.textContent = ok ? "Đã chép" : "Lỗi chép";
          setTimeout(() => { btn.textContent = prev; }, 1400);
        };
        if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(text).then(() => finish(true), () => finish(false));
        } else {
          const ta = document.createElement("textarea");
          ta.value = text;
          document.body.appendChild(ta);
          ta.select();
          try { document.execCommand("copy"); finish(true); } catch (_) { finish(false); }
          document.body.removeChild(ta);
        }
      });
    });
  }

  function initSourceExplorer() {
    const explorer = document.getElementById("sourceExplorer");
    if (!explorer) return;

    const tabs = explorer.querySelectorAll(".source-tab");
    const panes = explorer.querySelectorAll(".source-pane");

    function activateTab(tabIndex) {
      tabs.forEach((t, i) => {
        const active = i === tabIndex;
        t.classList.toggle("active", active);
        t.setAttribute("aria-selected", String(active));
      });
      panes.forEach((p, i) => {
        p.classList.toggle("active", i === tabIndex);
      });
    }

    tabs.forEach((tab, idx) => {
      tab.addEventListener("click", () => activateTab(idx));
    });

    function highlightLines(fileIdx, startLine, endLine) {
      const idx = Math.max(0, Math.min(panes.length - 1, fileIdx));
      activateTab(idx);
      const pane = panes[idx];
      if (!pane) return;

      pane.querySelectorAll(".src-line.hl").forEach((l) => l.classList.remove("hl"));
      let firstEl = null;
      for (let ln = startLine; ln <= endLine; ln++) {
        const row = pane.querySelector(`.src-line[data-ln="${ln}"]`);
        if (row) {
          row.classList.add("hl");
          if (!firstEl) firstEl = row;
        }
      }

      explorer.scrollIntoView({ behavior: "smooth", block: "start" });
      if (firstEl) {
        setTimeout(() => {
          const offset = Math.max(0, firstEl.offsetTop - 90);
          pane.scrollTo({ top: offset, behavior: "smooth" });
        }, 220);
      }
    }

    document.querySelectorAll(".line-jump-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        const fileIdx = parseInt(btn.getAttribute("data-file-idx") || "0", 10);
        const start = parseInt(btn.getAttribute("data-start") || "1", 10);
        const end = parseInt(btn.getAttribute("data-end") || String(start), 10);
        highlightLines(fileIdx, start, end);
      });
    });

    const clearBtn = document.getElementById("clearHighlightBtn");
    if (clearBtn) {
      clearBtn.addEventListener("click", () => {
        explorer.querySelectorAll(".src-line.hl").forEach((l) => l.classList.remove("hl"));
      });
    }
  }

  function initQuiz() {
    const section = document.getElementById("quizSection");
    if (!section) return;
    const items = section.querySelectorAll(".quiz-item");
    const scoreEl = document.getElementById("quizScore");
    const results = new Map();

    function updateScore() {
      if (!scoreEl) return;
      let correct = 0;
      results.forEach((v) => { if (v) correct++; });
      scoreEl.textContent = `Điểm: ${correct} / ${items.length}`;
    }

    items.forEach((item, qIdx) => {
      const correctIdx = parseInt(item.getAttribute("data-answer") || "0", 10);
      const explain = item.getAttribute("data-explain") || "";
      const opts = item.querySelectorAll(".quiz-opt");
      const fb = item.querySelector(".quiz-feedback");

      opts.forEach((opt, oIdx) => {
        opt.addEventListener("click", () => {
          opts.forEach((b) => {
            b.classList.remove("is-correct", "is-wrong");
          });
          const isOk = oIdx === correctIdx;
          results.set(qIdx, isOk);
          if (isOk) {
            opt.classList.add("is-correct");
          } else {
            opt.classList.add("is-wrong");
            if (opts[correctIdx]) opts[correctIdx].classList.add("is-correct");
          }
          if (fb) {
            fb.className = `quiz-feedback show ${isOk ? "ok" : "err"}`;
            fb.textContent = (isOk ? "Chính xác! " : "Chưa đúng. ") + explain;
          }
          updateScore();
        });
      });
    });

    updateScore();
  }

  function initHubSearch() {
    const input = document.getElementById("hubSearchInput");
    if (!input) return;
    const cards = document.querySelectorAll(".hub-card");
    const emptyEl = document.getElementById("hubEmptySearch");

    input.addEventListener("input", () => {
      const q = input.value.trim().toLowerCase();
      let shown = 0;
      cards.forEach((c) => {
        const hay = (c.textContent || "").toLowerCase();
        const match = !q || hay.includes(q);
        c.style.display = match ? "" : "none";
        if (match) shown++;
      });
      if (emptyEl) emptyEl.style.display = shown === 0 ? "block" : "none";
    });

    const resumeBtn = document.getElementById("hubResumeBtn");
    if (resumeBtn) {
      resumeBtn.addEventListener("click", () => {
        const done = loadDone();
        const ordered = Array.from(document.querySelectorAll(".hub-card[data-lesson-id]"));
        const nextCard = ordered.find((c) => !done.has(c.getAttribute("data-lesson-id"))) || ordered[0];
        if (nextCard && nextCard.getAttribute("href")) {
          window.location.href = nextCard.getAttribute("href");
        }
      });
    }
  }

  document.addEventListener("DOMContentLoaded", () => {
    initTheme();
    syncProgressUI();
    initDoneButton();
    initMobileDrawer();
    initReadingProgress();
    initCodeCopyButtons();
    initSourceExplorer();
    initQuiz();
    initHubSearch();

    // Auto-mount interactive lesson lab if registered
    const labId = document.body.getAttribute("data-lab-id");
    const mount = document.getElementById("labMount");
    if (labId && mount && window.VBLabs && typeof window.VBLabs[labId] === "function") {
      window.VBLabs[labId](mount);
    }
  });
})();
