/* VoiceBridge 2026 — Interactive Hardware Labs (Part 1: Lessons 01 to 07)
 * Every lab simulates the exact logic of the corresponding Verilog module offline in-browser.
 */
(function () {
  window.VBLabs = window.VBLabs || {};

  function esc(s) {
    return String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  }

  function hex(n, width) {
    return "0x" + (n >>> 0).toString(16).toUpperCase().padStart(width, "0");
  }

  function bin(n, width) {
    return (n >>> 0).toString(2).padStart(width, "0").slice(-width);
  }

  /* =========================================================================
   * LAB 01: CPU Sequential vs FPGA Parallel + Bit-Vector & <= vs = Lab
   * ========================================================================= */
  window.VBLabs.lab01 = function (mount) {
    let tick = 0;
    let bits = 0b10100101;
    let swapA = 5, swapB = 9;
    let swapMode = "nonblocking";

    mount.innerHTML = `
      <div class="lab-controls">
        <button type="button" class="btn btn-primary" id="l01Step">Đánh +1 nhịp Clock (10 ns)</button>
        <button type="button" class="btn" id="l01Reset">Đặt lại Clock = 0</button>
        <span class="meta-chip" id="l01ClkDisp">Clock: 0 (0 ns)</span>
      </div>
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:12px;margin-bottom:16px;">
        <div class="lab-stage" id="l01CpuBox"></div>
        <div class="lab-stage" id="l01FpgaBox"></div>
      </div>
      <div style="border-top:1px solid var(--border);padding-top:14px;margin-top:6px;">
        <div style="font-weight:700;margin-bottom:8px;">Thử nghiệm Bus 8-bit <code>reg [7:0] data</code>, cắt bit và phép gán <code>&lt;=</code> vs <code>=</code></div>
        <div class="lab-controls" id="l01BitBtns"></div>
        <div class="lab-readout-grid" id="l01BitReadout"></div>
        <div class="lab-controls" style="margin-top:10px;">
          <button type="button" class="btn btn-accent" id="l01SwapNB">Chạy hoán đổi bằng &lt;= (đúng phần cứng)</button>
          <button type="button" class="btn" id="l01SwapB">Chạy hoán đổi bằng = (bị ghi đè!)</button>
          <button type="button" class="btn" id="l01SwapReset">Khôi phục a=5, b=9</button>
        </div>
        <div class="lab-log" id="l01SwapLog"></div>
      </div>
    `;

    const blocks = ["Đọc Micro I2S", "Phát Loa I2S", "Gửi/Nhận UART", "Quét LED 7 đoạn"];

    function render() {
      document.getElementById("l01ClkDisp").textContent = `Clock: ${tick} (${tick * 10} ns)`;
      const cpuActive = tick === 0 ? -1 : (tick - 1) % 4;
      document.getElementById("l01CpuBox").innerHTML =
        `<div style="color:#f59e0b;font-weight:700;margin-bottom:6px;">CPU 1 nhân (Chạy TUẦN TỰ từng khối)</div>` +
        blocks.map((name, i) => {
          const run = i === cpuActive;
          return `<div style="padding:4px 8px;margin:4px 0;border-radius:4px;background:${run ? "#92400e" : "#1a2232"};color:${run ? "#fff" : "#94a3b8"};">${run ? "[ĐANG CHẠY]" : "[ĐANG ĐỢI]  "} ${name}</div>`;
        }).join("");

      document.getElementById("l01FpgaBox").innerHTML =
        `<div style="color:#2dd4bf;font-weight:700;margin-bottom:6px;">FPGA Basys 3 (Tất cả chạy SONG SONG)</div>` +
        blocks.map((name) => {
          const run = tick > 0;
          return `<div style="padding:4px 8px;margin:4px 0;border-radius:4px;background:${run ? "#0f766e" : "#1a2232"};color:${run ? "#fff" : "#94a3b8"};">${run ? "[CHẠY CÙNG LÚC]" : "[CHỜ CLOCK]   "} ${name}</div>`;
        }).join("");

      const bitBtns = document.getElementById("l01BitBtns");
      bitBtns.innerHTML = "";
      for (let b = 7; b >= 0; b--) {
        const val = (bits >> b) & 1;
        const btn = document.createElement("button");
        btn.type = "button";
        btn.className = val ? "btn btn-primary" : "btn";
        btn.style.minWidth = "56px";
        btn.style.fontFamily = "var(--font-mono)";
        btn.textContent = `[${b}]=${val}`;
        btn.addEventListener("click", () => { bits ^= (1 << b); render(); });
        bitBtns.appendChild(btn);
      }

      const bStr = bin(bits, 8);
      const hi = (bits >> 4) & 0xF;
      const lo = bits & 0xF;
      const andRed = bits === 0xFF ? 1 : 0;
      const orRed = bits !== 0 ? 1 : 0;
      document.getElementById("l01BitReadout").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">Nhị phân / Hex / Thập phân</span><span class="lab-metric-val">8'b${bStr} | ${hex(bits, 2)} | ${bits}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Cắt bit data[7:4] &amp; data[3:0]</span><span class="lab-metric-val">4'b${bin(hi, 4)} (${hi}) &amp; 4'b${bin(lo, 4)} (${lo})</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Thu gọn &amp;data / |data</span><span class="lab-metric-val">&amp;data = ${andRed} , |data = ${orRed}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Ghép {1'b1, data[6:0]}</span><span class="lab-metric-val">${hex(0x80 | (bits & 0x7F), 2)} (Gói Audio!)</span></div>
      `;

      const swapLog = document.getElementById("l01SwapLog");
      if (swapMode === "nonblocking") {
        swapLog.innerHTML = `Trạng thái hiện tại: <strong>a = ${swapA}</strong>, <strong>b = ${swapB}</strong>. Với <code>a &lt;= b; b &lt;= a;</code>, cả hai đọc vế phải cùng lúc ở sườn lên clock nên hoán đổi hoàn hảo.`;
      } else {
        swapLog.innerHTML = `Trạng thái hiện tại: <strong>a = ${swapA}</strong>, <strong>b = ${swapB}</strong>. Với <code>a = b; b = a;</code>, dòng 1 ghi đè ngay vào <code>a</code> làm mất giá trị cũ nên cả hai đều thành <strong>${swapA}</strong>!`;
      }
    }

    document.getElementById("l01Step").addEventListener("click", () => { tick++; render(); });
    document.getElementById("l01Reset").addEventListener("click", () => { tick = 0; render(); });
    document.getElementById("l01SwapNB").addEventListener("click", () => {
      const oldA = swapA, oldB = swapB;
      swapA = oldB; swapB = oldA; swapMode = "nonblocking"; render();
    });
    document.getElementById("l01SwapB").addEventListener("click", () => {
      swapA = swapB; swapB = swapA; swapMode = "blocking"; render();
    });
    document.getElementById("l01SwapReset").addEventListener("click", () => {
      swapA = 5; swapB = 9; swapMode = "nonblocking"; render();
    });

    render();
  };

  /* =========================================================================
   * LAB 02: debounce.v — 2-FF Synchronizer + COUNT_MAX=4 Counter Waveform
   * ========================================================================= */
  window.VBLabs.lab02 = function (mount) {
    const COUNT_MAX = 4;
    let sync0 = 0, sync1 = 0, cnt = 0, sigOut = 0, sigIn = 0;
    let history = [];

    function reset() {
      sync0 = 0; sync1 = 0; cnt = 0; sigOut = 0; sigIn = 0;
      history = [{ clk: 0, sigIn: 0, sync0: 0, sync1: 0, cnt: 0, sigOut: 0 }];
    }

    function stepWith(inputBit) {
      sigIn = inputBit;
      const prevSync0 = sync0;
      const prevSync1 = sync1;
      const nextSync0 = sigIn;
      const nextSync1 = prevSync0;
      let nextCnt = cnt;
      let nextOut = sigOut;

      if (prevSync1 === sigOut) {
        nextCnt = 0;
      } else if (cnt === COUNT_MAX - 1) {
        nextOut = prevSync1;
        nextCnt = 0;
      } else {
        nextCnt = cnt + 1;
      }

      sync0 = nextSync0;
      sync1 = nextSync1;
      cnt = nextCnt;
      sigOut = nextOut;
      history.push({ clk: history.length, sigIn, sync0, sync1, cnt, sigOut });
      if (history.length > 22) history.shift();
    }

    mount.innerHTML = `
      <div class="lab-controls">
        <button type="button" class="btn btn-primary" id="l02BounceOn">Bấm nút có rung (1,0,1,1,1,1,1,1)</button>
        <button type="button" class="btn" id="l02BounceOff">Nhả nút có rung (0,1,0,0,0,0,0,0)</button>
        <button type="button" class="btn" id="l02In1">+1 Clock (sig_in = 1)</button>
        <button type="button" class="btn" id="l02In0">+1 Clock (sig_in = 0)</button>
        <button type="button" class="btn" id="l02Reset">Reset mạch</button>
      </div>
      <div class="lab-readout-grid" id="l02Metrics"></div>
      <div class="lab-stage" id="l02Wave"></div>
      <div class="lab-log" id="l02Explain"></div>
    `;

    function drawWave(rows) {
      const stepW = 30;
      const padL = 86;
      const w = padL + Math.max(12, history.length) * stepW + 16;
      const rowH = 38;
      const h = rows.length * rowH + 22;

      let svg = `<svg viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" style="max-width:100%;height:auto;display:block;">`;
      rows.forEach((r, ri) => {
        const yBase = 16 + ri * rowH;
        svg += `<text x="6" y="${yBase + 18}" fill="${r.color}" font-size="11.5" font-weight="700" font-family="Consolas,monospace">${r.label}</text>`;
        if (r.type === "bit") {
          let d = "";
          history.forEach((pt, idx) => {
            const x = padL + idx * stepW;
            const y = pt[r.key] ? yBase + 4 : yBase + 24;
            if (idx === 0) d += `M ${x} ${y} L ${x + stepW} ${y}`;
            else {
              const prevY = history[idx - 1][r.key] ? yBase + 4 : yBase + 24;
              if (prevY !== y) d += ` L ${x} ${y}`;
              d += ` L ${x + stepW} ${y}`;
            }
          });
          svg += `<path d="${d}" fill="none" stroke="${r.color}" stroke-width="2.2" />`;
        } else {
          history.forEach((pt, idx) => {
            const x = padL + idx * stepW;
            const v = pt[r.key];
            svg += `<rect x="${x + 2}" y="${yBase + 4}" width="${stepW - 4}" height="20" rx="3" fill="${v === COUNT_MAX - 1 ? "#b45309" : "#1e293b"}" stroke="${r.color}" stroke-width="1"/>`;
            svg += `<text x="${x + stepW / 2}" y="${yBase + 18}" text-anchor="middle" fill="#fff" font-size="11" font-family="Consolas,monospace">${v}</text>`;
          });
        }
      });
      svg += `</svg>`;
      return svg;
    }

    function render(msg) {
      document.getElementById("l02Metrics").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">Đầu vào thô sig_in</span><span class="lab-metric-val">${sigIn}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">2-FF sync[1:0]</span><span class="lab-metric-val">2'b${sync1}${sync0}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Bộ đếm cnt (COUNT_MAX=${COUNT_MAX})</span><span class="lab-metric-val">${cnt} / ${COUNT_MAX - 1}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Đầu ra sạch sig_out</span><span class="lab-metric-val" style="color:${sigOut ? "var(--ok)" : "var(--ink)"}">${sigOut}</span></div>
      `;
      document.getElementById("l02Wave").innerHTML = drawWave([
        { label: "sig_in", key: "sigIn", type: "bit", color: "#f87171" },
        { label: "sync[0]", key: "sync0", type: "bit", color: "#fbbf24" },
        { label: "sync[1]", key: "sync1", type: "bit", color: "#38bdf8" },
        { label: "cnt", key: "cnt", type: "num", color: "#c084fc" },
        { label: "sig_out", key: "sigOut", type: "bit", color: "#4ade80" }
      ]);
      document.getElementById("l02Explain").innerHTML = msg ||
        "Quan sát sóng: khi <code>sig_in</code> bị nảy ngược (màu đỏ), <code>cnt</code> lập tức bị xóa về 0. Chỉ khi <code>sync[1]</code> đứng yên đủ 4 nhịp thì <code>sig_out</code> (xanh lá) mới đổi trạng thái.";
    }

    document.getElementById("l02BounceOn").addEventListener("click", () => {
      [1, 0, 1, 1, 1, 1, 1, 1].forEach(stepWith);
      render("Đã bơm chuỗi bấm nút có 1 nhịp rung giữa chừng: thấy rõ <code>cnt</code> bị xóa về 0 rồi đếm lại đủ 0→1→2→3 mới chốt <code>sig_out = 1</code>.");
    });
    document.getElementById("l02BounceOff").addEventListener("click", () => {
      [0, 1, 0, 0, 0, 0, 0, 0].forEach(stepWith);
      render("Đã bơm chuỗi nhả nút có 1 nhịp rung: mạch lọc đối xứng cả chiều 1→0 y hệt chiều 0→1.");
    });
    document.getElementById("l02In1").addEventListener("click", () => { stepWith(1); render(); });
    document.getElementById("l02In0").addEventListener("click", () => { stepWith(0); render(); });
    document.getElementById("l02Reset").addEventListener("click", () => { reset(); render("Đã reset toàn bộ thanh ghi về 0."); });

    reset();
    render();
  };

  /* =========================================================================
   * LAB 03: vu_meter.v — 24-bit Signed 2's Complement, Peak Decay & 7 LEDs
   * ========================================================================= */
  window.VBLabs.lab03 = function (mount) {
    let sample = 0;
    let peak = 0;

    mount.innerHTML = `
      <div class="lab-controls">
        <label class="lab-slider-wrap">
          Mẫu 24-bit có dấu:
          <input type="range" id="l03Slider" min="-8388608" max="8388607" step="1024" value="0" style="width:200px;" />
        </label>
        <button type="button" class="btn btn-primary" id="l03Feed">Nạp mẫu (sample_valid=1)</button>
        <button type="button" class="btn btn-accent" id="l03Clap">Vỗ tay (-4,000,000)</button>
        <button type="button" class="btn" id="l03Decay">Cho suy giảm 1000 mẫu im lặng</button>
        <button type="button" class="btn" id="l03Reset">Đặt peak = 0</button>
      </div>
      <div class="lab-stage" style="margin-bottom:12px;">
        <div style="font-size:0.78rem;color:#94a3b8;margin-bottom:8px;">7 Đèn LED trên bo Basys 3 (mỗi bậc tăng 4 lần biên độ = +12 dB)</div>
        <div class="led-bank" id="l03Leds"></div>
      </div>
      <div class="lab-readout-grid" id="l03Metrics"></div>
      <div class="lab-log" id="l03Log"></div>
    `;

    function abs24(s) {
      if (s === -8388608) return 8388607;
      return s < 0 ? -s : s;
    }

    function feedSample(s) {
      sample = s;
      const a = abs24(s);
      if (a >= peak) {
        peak = a;
      } else if (peak > 0) {
        const drop = (peak >>> 12) + 1;
        peak = peak > drop ? peak - drop : 0;
      }
    }

    function render(note) {
      const a = abs24(sample);
      const u24 = sample < 0 ? (0x1000000 + sample) : sample;
      const ledsEl = document.getElementById("l03Leds");
      ledsEl.innerHTML = "";
      for (let i = 0; i < 7; i++) {
        const shift = 8 + 2 * i;
        const on = (peak >>> shift) !== 0;
        const div = document.createElement("div");
        div.className = "led-lamp" + (on ? (i >= 6 ? " on-red" : i >= 4 ? " on-amber" : " on-green") : "");
        div.textContent = `L${i}`;
        div.title = `Ngưỡng: |peak[23:${shift}] (>= 2^${shift} = ${(1 << shift).toLocaleString("en-US")})`;
        ledsEl.appendChild(div);
      }

      document.getElementById("l03Metrics").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">sample (24-bit signed)</span><span class="lab-metric-val">${sample.toLocaleString("en-US")} (${hex(u24, 6)})</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Bit dấu sample[23]</span><span class="lab-metric-val">${sample < 0 ? "1 (Số âm -> đảo bit + 1)" : "0 (Số dương)"}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">abs_val = |sample|</span><span class="lab-metric-val">${a.toLocaleString("en-US")}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Thanh ghi peak (giữ đỉnh)</span><span class="lab-metric-val">${peak.toLocaleString("en-US")} (tụt/nhịp: ${(peak >>> 12) + 1})</span></div>
      `;
      document.getElementById("l03Log").innerHTML = note ||
        `Thử kéo thanh trượt về phía <strong>số âm</strong> rồi bấm <strong>Nạp mẫu</strong>: mạch lấy <code>~sample + 1</code> nên biên độ âm vẫn làm đèn LED sáng đúng như biên độ dương.`;
    }

    const slider = document.getElementById("l03Slider");
    slider.addEventListener("input", () => {
      sample = parseInt(slider.value, 10);
      render();
    });
    document.getElementById("l03Feed").addEventListener("click", () => {
      feedSample(parseInt(slider.value, 10));
      render("Đã nạp 1 mẫu vào <code>vu_meter</code>: nếu <code>abs_val >= peak</code> thì đỉnh bật lên ngay tức thì, ngược lại tụt êm theo <code>(peak >> 12) + 1</code>.");
    });
    document.getElementById("l03Clap").addEventListener("click", () => {
      slider.value = "-4000000";
      feedSample(-4000000);
      render("Tiếng vỗ tay biên độ âm -4,000,000 -> trị tuyệt đối 4,000,000 >= 2^20 -> sáng cả 7 đèn L0..L6!");
    });
    document.getElementById("l03Decay").addEventListener("click", () => {
      slider.value = "0";
      for (let k = 0; k < 1000; k++) feedSample(0);
      render("Sau 1000 mẫu im lặng (~20.5 ms ở 48.8 kHz), <code>peak</code> rơi dần êm ái. Bấm thêm vài lần sẽ thấy phần <code>- 1</code> kéo <code>peak</code> về đúng 0 thay vì kẹt ở 4095.");
    });
    document.getElementById("l03Reset").addEventListener("click", () => {
      slider.value = "0"; sample = 0; peak = 0; render("Đã xóa peak về 0.");
    });

    render();
  };

  /* =========================================================================
   * LAB 04: seven_seg_ctrl.v — 4-Digit TDM Scanner & Division-free BCD
   * ========================================================================= */
  window.VBLabs.lab04 = function (mount) {
    // Active-low 7-seg bit patterns from seven_seg_ctrl.v: seg[6:0] = {g,f,e,d,c,b,a}
    const GLYPHS = {
      "0": 0b1000000, "1": 0b1111001, "2": 0b0100100, "3": 0b0110000,
      "4": 0b0011001, "5": 0b0010010, "6": 0b0000010, "7": 0b1111000,
      "8": 0b0000000, "9": 0b0010000, "r": 0b0101111, "E": 0b0000110,
      "d": 0b0100001, "y": 0b0010001, "c": 0b0100111, "t": 0b0000111,
      "A": 0b0001000, "n": 0b0101011, "P": 0b0001100, "L": 0b1000111,
      " ": 0b1111111
    };
    const MODES = {
      ready: ["r", "E", "d", "y"],
      rec:   [" ", "r", "E", "c"],
      tran:  ["t", "r", "A", "n"],
      play:  ["P", "L", "A", "y"],
      err:   [" ", "E", "r", "r"]
    };

    let mode = "ready";
    let latency = 732;
    let lcdOk = true;
    let slowScan = true;
    let activeDigit = 0; // 0 = rightmost (AN0), 3 = leftmost (AN3)
    let timer = null;

    mount.innerHTML = `
      <div class="lab-controls">
        <button type="button" class="btn btn-primary" data-m="ready">rEdy (0)</button>
        <button type="button" class="btn" data-m="rec">rEc (1)</button>
        <button type="button" class="btn" data-m="tran">trAn (2)</button>
        <button type="button" class="btn" data-m="play">PLAy (3)</button>
        <button type="button" class="btn" data-m="err">Err (4)</button>
        <button type="button" class="btn btn-accent" data-m="lat">Hiện độ trễ (ms)</button>
      </div>
      <div class="lab-controls">
        <label class="lab-slider-wrap">
          Độ trễ (ms):
          <input type="range" id="l04Lat" min="0" max="9999" value="732" style="width:160px;" />
          <strong id="l04LatVal">732 ms</strong>
        </label>
        <button type="button" class="btn" id="l04ScanMode">Quét chậm (thấy rõ từng số bật lần lượt)</button>
        <button type="button" class="btn" id="l04Step">Quét +1 chữ số</button>
        <label class="lab-slider-wrap"><input type="checkbox" id="l04Dp" checked /> LCD OK (DP sáng)</label>
      </div>
      <div class="lab-stage" id="l04Display" style="display:flex;justify-content:center;padding:18px;"></div>
      <div class="lab-readout-grid" id="l04Metrics"></div>
      <div class="lab-log" id="l04BcdLog"></div>
    `;

    function getChars() {
      if (mode !== "lat") return MODES[mode];
      const d3 = Math.floor(latency / 1000) % 10;
      const d2 = Math.floor(latency / 100) % 10;
      const d1 = Math.floor(latency / 10) % 10;
      const d0 = latency % 10;
      return [
        d3 === 0 ? " " : String(d3),
        (d3 === 0 && d2 === 0) ? " " : String(d2),
        (d3 === 0 && d2 === 0 && d1 === 0) ? " " : String(d1),
        String(d0)
      ];
    }

    function digitSvg(ch, lit, dpOn, label) {
      const pat = GLYPHS[ch] ?? 0b1111111;
      const segOn = (bit) => lit && (((pat >> bit) & 1) === 0);
      const col = (on) => (on ? "#ff3b30" : "#222b38");
      return `
        <g>
          <rect x="0" y="0" width="68" height="108" rx="6" fill="#121721" stroke="${lit ? "#f59e0b" : "#263144"}" stroke-width="${lit ? 2 : 1}"/>
          <polygon points="16,12 52,12 48,18 20,18" fill="${col(segOn(0))}"/>
          <polygon points="54,14 54,50 48,46 48,20" fill="${col(segOn(1))}"/>
          <polygon points="54,54 54,90 48,84 48,58" fill="${col(segOn(2))}"/>
          <polygon points="16,92 52,92 48,86 20,86" fill="${col(segOn(3))}"/>
          <polygon points="14,54 14,90 20,84 20,58" fill="${col(segOn(4))}"/>
          <polygon points="14,14 14,50 20,46 20,20" fill="${col(segOn(5))}"/>
          <polygon points="18,52 22,48 46,48 50,52 46,56 22,56" fill="${col(segOn(6))}"/>
          <circle cx="60" cy="92" r="4" fill="${col(lit && dpOn)}"/>
          <text x="34" y="124" text-anchor="middle" fill="${lit ? "#fbbf24" : "#64748b"}" font-size="11" font-family="Consolas,monospace">${label}</text>
        </g>
      `;
    }

    function render() {
      const chars = getChars(); // index 0=AN3 (left), 3=AN0 (right)
      const activeArrIdx = 3 - activeDigit; // activeDigit 0 -> AN0 -> chars[3]
      const anVal = (~(1 << activeDigit)) & 0xF;
      const activeChar = chars[activeArrIdx];
      const activeSeg = GLYPHS[activeChar] ?? 0b1111111;

      let svg = `<svg viewBox="0 0 326 132" width="326" height="132" style="max-width:100%;height:auto;">`;
      for (let i = 0; i < 4; i++) {
        const digPos = 3 - i; // 3,2,1,0
        const lit = !slowScan || digPos === activeDigit;
        const dpOn = (digPos === 0) && lcdOk;
        svg += `<g transform="translate(${8 + i * 80}, 4)">${digitSvg(chars[i], lit, dpOn, `AN${digPos}`)}</g>`;
      }
      svg += `</svg>`;
      document.getElementById("l04Display").innerHTML = svg;

      document.getElementById("l04Metrics").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">Số đang quét (dig_sel)</span><span class="lab-metric-val">${activeDigit} (AN${activeDigit})</span></div>
        <div class="lab-metric"><span class="lab-metric-label">an[3:0] (Active-Low: 0=Bật)</span><span class="lab-metric-val">4'b${bin(anVal, 4)}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">seg[6:0] cho '${activeChar === " " ? "trống" : activeChar}'</span><span class="lab-metric-val">7'b${bin(activeSeg, 7)}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">dp (Active-Low)</span><span class="lab-metric-val">${(activeDigit === 0 && lcdOk) ? "0 (Sáng)" : "1 (Tắt)"}</span></div>
      `;

      const d3 = Math.floor(latency / 1000) % 10;
      const d2 = Math.floor(latency / 100) % 10;
      const d1 = Math.floor(latency / 10) % 10;
      const d0 = latency % 10;
      document.getElementById("l04BcdLog").innerHTML =
        `Hàm <code>to_bcd(${latency})</code> tách không cần mạch chia: trừ lặp 1000 được <strong>${d3}</strong> lần → trừ lặp 100 được <strong>${d2}</strong> lần → trừ lặp 10 được <strong>${d1}</strong> lần → còn dư <strong>${d0}</strong>.` +
        (slowScan ? " Đang bật <strong>quét chậm</strong> để thấy rõ tại 1 thời điểm chỉ đúng 1 bóng LED được cấp điện." : " Đang mô phỏng tốc độ thật <strong>1.5 kHz</strong>: lưu ảnh võng mạc làm mắt thấy cả 4 số sáng cùng lúc!");
    }

    function restartTimer() {
      if (timer) clearInterval(timer);
      timer = setInterval(() => {
        activeDigit = (activeDigit + 1) & 3;
        render();
      }, slowScan ? 650 : 90);
    }

    mount.querySelectorAll("[data-m]").forEach((btn) => {
      btn.addEventListener("click", () => {
        mode = btn.getAttribute("data-m");
        mount.querySelectorAll("[data-m]").forEach((b) => b.classList.remove("btn-primary"));
        btn.classList.add("btn-primary");
        render();
      });
    });

    const latSlider = document.getElementById("l04Lat");
    latSlider.addEventListener("input", () => {
      latency = parseInt(latSlider.value, 10);
      document.getElementById("l04LatVal").textContent = `${latency} ms`;
      mode = "lat";
      render();
    });

    const scanBtn = document.getElementById("l04ScanMode");
    scanBtn.addEventListener("click", () => {
      slowScan = !slowScan;
      scanBtn.textContent = slowScan ? "Quét chậm (thấy rõ từng số bật lần lượt)" : "Quét nhanh 1.5 kHz (cả 4 số sáng đều)";
      restartTimer();
      render();
    });

    document.getElementById("l04Step").addEventListener("click", () => {
      if (timer) { clearInterval(timer); timer = null; }
      slowScan = true;
      activeDigit = (activeDigit + 1) & 3;
      render();
    });

    document.getElementById("l04Dp").addEventListener("change", (ev) => {
      lcdOk = ev.target.checked;
      render();
    });

    render();
    restartTimer();
  };

  /* =========================================================================
   * LAB 05: uart_tx.v & uart_rx.v — 2 Mbaud 8N1 Frame & Mid-Bit Sampling
   * ========================================================================= */
  window.VBLabs.lab05 = function (mount) {
    let txByte = 0x4B; // 'K' Credit byte
    let bitStep = 0; // 0 = IDLE, 1 = START, 2..9 = D0..D7, 10 = STOP

    mount.innerHTML = `
      <div class="lab-controls">
        <label class="lab-slider-wrap">
          Byte gửi (Hex):
          <select id="l05Preset" class="lab-input" style="min-height:30px;padding:3px 8px;">
            <option value="75">0x4B ('K' - Credit nạp loa)</option>
            <option value="127">0x7F (Lệnh Flush xóa FIFO)</option>
            <option value="126">0x7E (Lệnh ghi 32 ký tự LCD)</option>
            <option value="133">0x85 (Byte 0 gói Audio, bit7=1)</option>
            <option value="65">0x41 ('A' - 0100_0001)</option>
          </select>
        </label>
        <button type="button" class="btn btn-primary" id="l05Next">Phát +1 Bit (50 clock = 500 ns)</button>
        <button type="button" class="btn" id="l05All">Hoàn tất cả khung 10 bit</button>
        <button type="button" class="btn" id="l05Reset">Về trạng thái IDLE</button>
      </div>
      <div class="fsm-pills" id="l05Fsm"></div>
      <div class="lab-stage" id="l05Wave"></div>
      <div class="lab-readout-grid" id="l05Metrics"></div>
      <div class="lab-log" id="l05Log"></div>
    `;

    function getBits() {
      const arr = [1, 0]; // IDLE(1), START(0)
      for (let i = 0; i < 8; i++) arr.push((txByte >> i) & 1);
      arr.push(1); // STOP(1)
      return arr;
    }

    function render() {
      const frame = getBits();
      const labels = ["IDLE", "START", "D0", "D1", "D2", "D3", "D4", "D5", "D6", "D7", "STOP"];
      const states = ["S_IDLE", "S_START", "S_DATA", "S_STOP"];
      const curState = bitStep === 0 ? "S_IDLE" : bitStep === 1 ? "S_START" : bitStep <= 9 ? "S_DATA" : "S_STOP";

      document.getElementById("l05Fsm").innerHTML = states.map((s) =>
        `<span class="fsm-pill${s === curState ? " active" : ""}">${s}</span>`
      ).join("");

      const cellW = 58, padL = 16, h = 112, w = padL * 2 + frame.length * cellW;
      let svg = `<svg viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" style="max-width:100%;height:auto;display:block;">`;
      let pathD = "";
      frame.forEach((b, i) => {
        const x = padL + i * cellW;
        const y = b ? 28 : 74;
        if (i === 0) pathD += `M ${x} ${y} L ${x + cellW} ${y}`;
        else {
          const py = frame[i - 1] ? 28 : 74;
          if (py !== y) pathD += ` L ${x} ${y}`;
          pathD += ` L ${x + cellW} ${y}`;
        }
        const active = i === bitStep;
        svg += `<rect x="${x}" y="12" width="${cellW}" height="76" fill="${active ? "rgba(245,158,11,0.18)" : "transparent"}" stroke="#1f2937" stroke-width="1"/>`;
        svg += `<text x="${x + cellW / 2}" y="103" text-anchor="middle" fill="${active ? "#fbbf24" : "#94a3b8"}" font-size="11" font-family="Consolas,monospace">${labels[i]}</text>`;
        // Mid-bit sample dot for START, D0..D7, STOP once reached
        if (i >= 1 && i <= bitStep) {
          svg += `<circle cx="${x + cellW / 2}" cy="${y}" r="4.5" fill="#2dd4bf" stroke="#0f172a" stroke-width="1.5"/>`;
        }
      });
      svg += `<path d="${pathD}" fill="none" stroke="#38bdf8" stroke-width="2.6"/>`;
      svg += `</svg>`;
      document.getElementById("l05Wave").innerHTML = svg;

      const rxCount = Math.max(0, Math.min(8, bitStep - 1));
      let rxRecovered = 0;
      for (let i = 0; i < rxCount; i++) rxRecovered |= ((txByte >> i) & 1) << i;

      document.getElementById("l05Metrics").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">Byte gốc tx_data</span><span class="lab-metric-val">${hex(txByte, 2)} (8'b${bin(txByte, 8)})</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Pha hiện tại</span><span class="lab-metric-val">${labels[bitStep]} (mức dây = ${frame[bitStep]})</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Thời gian đã truyền</span><span class="lab-metric-val">${bitStep * 50} clock (${bitStep * 0.5} us)</span></div>
        <div class="lab-metric"><span class="lab-metric-label">uart_rx đã gom (${rxCount}/8 bit)</span><span class="lab-metric-val">${hex(rxRecovered, 2)} ${bitStep === 10 ? "-> rx_valid=1!" : ""}</span></div>
      `;
      document.getElementById("l05Log").innerHTML =
        `Chấm tròn màu ngọc là thời điểm <code>uart_rx</code> lấy mẫu đúng <strong>giữa bit</strong> (<code>clk_cnt == 25</code> trong 50 chu kỳ). Bit thấp nhất <code>D0</code> (LSB) luôn được gửi đi trước!`;
    }

    document.getElementById("l05Preset").addEventListener("change", (ev) => {
      txByte = parseInt(ev.target.value, 10);
      bitStep = 0;
      render();
    });
    document.getElementById("l05Next").addEventListener("click", () => {
      bitStep = bitStep < 10 ? bitStep + 1 : 0;
      render();
    });
    document.getElementById("l05All").addEventListener("click", () => { bitStep = 10; render(); });
    document.getElementById("l05Reset").addEventListener("click", () => { bitStep = 0; render(); });

    render();
  };

  /* =========================================================================
   * LAB 06: uart_rx_demux.v — 7-State FSM & Bit[7]==1 Self-Synchronization
   * ========================================================================= */
  window.VBLabs.lab06 = function (mount) {
    const STATES = ["S_IDLE", "S_AUD1", "S_AUD2", "S_LCD", "S_STAT", "S_LAT_HI", "S_LAT_LO"];
    let st = "S_IDLE";
    let audB0 = 0, audB1 = 0, lcdIdx = 0, latHi = 0;
    let outAudio = "Chưa có", outLcd = "", outStat = "0 (rEdy)", outLat = "0 ms";
    let lastMsg = "Chọn một gói tin bên trên để bơm từng byte vào chân <code>rx_data</code> của <code>uart_rx_demux</code>.";

    function feedByte(b) {
      const bit7 = (b & 0x80) !== 0;
      if (bit7) {
        const was = st;
        audB0 = b & 0x7F;
        st = "S_AUD1";
        lastMsg = `Nhận byte <strong>${hex(b, 2)}</strong> có <code>bit[7] == 1</code> -> Quy tắc ưu tiên Audio kéo thẳng FSM từ <code>${was}</code> về <strong>S_AUD1</strong> (bắt đầu gói Audio mới ngay lập tức, tự phục hồi nếu trước đó bị mất byte!).`;
        return;
      }
      if (st === "S_AUD1") {
        audB1 = b & 0x7F;
        st = "S_AUD2";
        lastMsg = `Ở <code>S_AUD1</code> nhận byte giữa <strong>${hex(b, 2)}</strong> (7 bit giữa) -> chuyển sang <strong>S_AUD2</strong>.`;
      } else if (st === "S_AUD2") {
        const s24 = ((audB0 << 17) | (audB1 << 10) | ((b & 0x7F) << 3)) >>> 0;
        outAudio = `${hex(s24, 6)} (audio_valid=1)`;
        st = "S_IDLE";
        lastMsg = `Ở <code>S_AUD2</code> nhận byte cuối <strong>${hex(b, 2)}</strong> -> ghép đủ 21 bit + <code>3'b000</code> thành mẫu 24-bit <strong>${hex(s24, 6)}</strong>, bật <code>audio_valid = 1</code>, quay về <strong>S_IDLE</strong>.`;
      } else if (st === "S_LCD") {
        outLcd += String.fromCharCode(b >= 32 && b <= 126 ? b : 32);
        lcdIdx++;
        if (lcdIdx >= 32) {
          st = "S_IDLE";
          lastMsg = `Nhận đủ 32 ký tự LCD -> bật xung <code>lcd_commit = 1</code> và quay về <strong>S_IDLE</strong>!`;
        } else {
          lastMsg = `Đang ghi ký tự thứ ${lcdIdx}/32 vào địa chỉ <code>lcd_wr_addr = ${lcdIdx - 1}</code>.`;
        }
      } else if (st === "S_STAT") {
        const names = ["rEdy", "rEc", "trAn", "PLAy", "Err"];
        outStat = `${b & 7} (${names[b & 7] || "?"})`;
        st = "S_IDLE";
        lastMsg = `Nhận mã trạng thái <strong>${b & 7}</strong> -> cập nhật LED 7 đoạn sang <strong>${outStat}</strong>, về <strong>S_IDLE</strong>.`;
      } else if (st === "S_LAT_HI") {
        latHi = b & 0x7F;
        st = "S_LAT_LO";
        lastMsg = `Nhận 7 bit cao độ trễ (${latHi}) -> sang <strong>S_LAT_LO</strong> chờ 7 bit thấp.`;
      } else if (st === "S_LAT_LO") {
        const ms = (latHi << 7) | (b & 0x7F);
        outLat = `${ms} ms`;
        st = "S_IDLE";
        lastMsg = `Ghép đủ 14 bit độ trễ: <strong>${ms} ms</strong> -> đẩy ra LED 7 đoạn, về <strong>S_IDLE</strong>.`;
      } else {
        // S_IDLE
        if (b === 0x7F) {
          outAudio = "FLUSHED (audio_flush=1)";
          lastMsg = `Nhận lệnh <strong>0x7F</strong> ở <code>S_IDLE</code> -> bật <code>audio_flush = 1</code> xóa sạch FIFO phát loa ngay lập tức!`;
        } else if (b === 0x7E) {
          lcdIdx = 0; outLcd = "";
          st = "S_LCD";
          lastMsg = `Nhận lệnh <strong>0x7E</strong> -> chuyển sang <strong>S_LCD</strong> chuẩn bị hứng 32 ký tự ASCII.`;
        } else if (b === 0x7C) {
          st = "S_STAT";
          lastMsg = `Nhận lệnh <strong>0x7C</strong> -> chuyển sang <strong>S_STAT</strong> chờ 1 byte mã trạng thái.`;
        } else if (b === 0x7B) {
          st = "S_LAT_HI";
          lastMsg = `Nhận lệnh <strong>0x7B</strong> -> chuyển sang <strong>S_LAT_HI</strong> chờ 2 byte độ trễ.`;
        } else {
          lastMsg = `Byte <strong>${hex(b, 2)}</strong> không khớp lệnh nào ở <code>S_IDLE</code> -> bỏ qua an toàn.`;
        }
      }
    }

    mount.innerHTML = `
      <div class="lab-controls">
        <button type="button" class="btn btn-primary" id="l06Aud">Bơm gói Audio (0x9A, 0x24, 0x10)</button>
        <button type="button" class="btn" id="l06Flush">Bơm Flush (0x7F)</button>
        <button type="button" class="btn" id="l06Stat">Bơm Status PLAy (0x7C, 0x03)</button>
        <button type="button" class="btn" id="l06Lat">Bơm Độ trễ 732 ms (0x7B, 0x05, 0x5C)</button>
        <button type="button" class="btn btn-accent" id="l06Drop">Rớt byte giữa chừng + Tự đồng bộ!</button>
        <button type="button" class="btn" id="l06Reset">Reset FSM</button>
      </div>
      <div class="fsm-pills" id="l06Fsm"></div>
      <div class="lab-readout-grid" id="l06Metrics"></div>
      <div class="lab-log" id="l06Log"></div>
    `;

    function render() {
      document.getElementById("l06Fsm").innerHTML = STATES.map((s) =>
        `<span class="fsm-pill${s === st ? " active" : ""}">${s}</span>`
      ).join("");
      document.getElementById("l06Metrics").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">Âm thanh audio_sample</span><span class="lab-metric-val">${esc(outAudio)}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Trạng thái status_code</span><span class="lab-metric-val">${esc(outStat)}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Độ trễ latency_ms</span><span class="lab-metric-val">${esc(outLat)}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">LCD đang gom</span><span class="lab-metric-val">${lcdIdx}/32 ký tự</span></div>
      `;
      document.getElementById("l06Log").innerHTML = lastMsg;
    }

    document.getElementById("l06Aud").addEventListener("click", () => { [0x9A, 0x24, 0x10].forEach(feedByte); render(); });
    document.getElementById("l06Flush").addEventListener("click", () => { feedByte(0x7F); render(); });
    document.getElementById("l06Stat").addEventListener("click", () => { [0x7C, 0x03].forEach(feedByte); render(); });
    document.getElementById("l06Lat").addEventListener("click", () => { [0x7B, 0x05, 0x5C].forEach(feedByte); render(); });
    document.getElementById("l06Drop").addEventListener("click", () => {
      feedByte(0x7E); // Enter S_LCD
      feedByte(0x48); // 'H' (only 1 of 32 bytes!)
      // Now simulate cable glitch: next audio frame arrives with bit[7]==1!
      feedByte(0xC1);
      render();
    });
    document.getElementById("l06Reset").addEventListener("click", () => {
      st = "S_IDLE"; lcdIdx = 0; outAudio = "Chưa có"; outStat = "0 (rEdy)"; outLat = "0 ms";
      lastMsg = "Đã reset FSM về <code>S_IDLE</code>."; render();
    });

    render();
  };

  /* =========================================================================
   * LAB 07: audio_player.v — Ring-Buffer BRAM FIFO & Credit Mechanism
   * ========================================================================= */
  window.VBLabs.lab07 = function (mount) {
    const DEPTH = 16;
    const CREDIT_STEP = 4; // Scaled from 256 so user sees credit pulse every 4 reads
    let mem = Array(DEPTH).fill(null);
    let wrPtr = 0, rdPtr = 0, count = 0, rdCnt = 0, nextVal = 1;
    let rdQ = "0x000000", creditPulse = false, lastNote = "";

    mount.innerHTML = `
      <div class="lab-controls">
        <button type="button" class="btn btn-primary" id="l07Wr">+ Ghi 1 mẫu (UART)</button>
        <button type="button" class="btn" id="l07Rd">- Đọc 1 mẫu (I2S)</button>
        <button type="button" class="btn btn-accent" id="l07Both">Ghi + Đọc đồng thời</button>
        <button type="button" class="btn" id="l07Burst">Bơm nhanh 6 mẫu</button>
        <button type="button" class="btn" id="l07Flush">Flush xóa đệm (0x7F)</button>
      </div>
      <div class="lab-stage" id="l07Ring" style="display:flex;justify-content:center;"></div>
      <div class="lab-readout-grid" id="l07Metrics"></div>
      <div class="lab-log" id="l07Log"></div>
    `;

    function step(wantWr, wantRd) {
      const doWr = wantWr && count < DEPTH;
      const doRd = wantRd && count > 0;
      creditPulse = false;

      if (doWr) {
        mem[wrPtr] = `S${nextVal++}`;
        wrPtr = (wrPtr + 1) % DEPTH;
      }
      if (doRd) {
        rdQ = mem[rdPtr] || "0x000000";
        mem[rdPtr] = null;
        rdPtr = (rdPtr + 1) % DEPTH;
        if (rdCnt === CREDIT_STEP - 1) {
          creditPulse = true;
          rdCnt = 0;
        } else {
          rdCnt++;
        }
      }
      if (doWr && !doRd) count++;
      else if (!doWr && doRd) count--;

      if (doWr && doRd) lastNote = `<strong>case(2'b11)</strong>: Ghi và Đọc trong cùng 1 chu kỳ -> cả <code>wr_ptr</code> và <code>rd_ptr</code> cùng tiến +1, nên <code>count</code> giữ nguyên (${count})!`;
      else if (doWr) lastNote = `Đã ghi vào ô <code>wr_ptr</code> trước đó -> tăng <code>count = ${count}</code>.`;
      else if (doRd) lastNote = `Đã đọc <strong>${rdQ}</strong> ra <code>rd_q</code> (độ trễ BRAM 1 chu kỳ).` + (creditPulse ? ` <strong>BẬT XUNG CREDIT (0x4B)</strong> báo PC bơm thêm dữ liệu!` : "");
      else if (wantWr && count === DEPTH) lastNote = `FIFO đang ĐẦY (<code>full = 1</code>) -> bỏ qua lệnh ghi để không đè lên mẫu chưa phát!`;
      else if (wantRd && count === 0) lastNote = `FIFO đang RỖNG (<code>empty = 1</code>) -> xuất <code>24'sd0</code> (im lặng) ra loa thay vì đọc rác!`;
    }

    function render() {
      const cx = 140, cy = 115, R = 82;
      let svg = `<svg viewBox="0 0 280 230" width="280" height="230" style="max-width:100%;height:auto;">`;
      svg += `<circle cx="${cx}" cy="${cy}" r="${R}" fill="none" stroke="#263144" stroke-width="2" stroke-dasharray="4 4"/>`;
      svg += `<text x="${cx}" y="${cy - 6}" text-anchor="middle" fill="#e6edf7" font-size="13" font-weight="700" font-family="Consolas,monospace">count = ${count}/${DEPTH}</text>`;
      svg += `<text x="${cx}" y="${cy + 14}" text-anchor="middle" fill="${creditPulse ? "#4ade80" : "#94a3b8"}" font-size="11" font-family="Consolas,monospace">${creditPulse ? "CREDIT = 1!" : `rd_cnt = ${rdCnt}/${CREDIT_STEP - 1}`}</text>`;

      for (let i = 0; i < DEPTH; i++) {
        const ang = (i / DEPTH) * Math.PI * 2 - Math.PI / 2;
        const x = cx + Math.cos(ang) * R;
        const y = cy + Math.sin(ang) * R;
        const filled = mem[i] !== null;
        const isWr = i === wrPtr;
        const isRd = i === rdPtr;
        const stroke = isWr && isRd ? "#fbbf24" : isWr ? "#38bdf8" : isRd ? "#4ade80" : "#334155";
        svg += `<circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="13" fill="${filled ? "#0f766e" : "#182030"}" stroke="${stroke}" stroke-width="${isWr || isRd ? 2.8 : 1.2}"/>`;
        svg += `<text x="${x.toFixed(1)}" y="${(y + 4).toFixed(1)}" text-anchor="middle" fill="#fff" font-size="9.5" font-family="Consolas,monospace">${filled ? mem[i] : i}</text>`;
      }
      svg += `</svg>`;
      document.getElementById("l07Ring").innerHTML = svg;

      document.getElementById("l07Metrics").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">wr_ptr (viền xanh dương)</span><span class="lab-metric-val">${wrPtr}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">rd_ptr (viền xanh lá)</span><span class="lab-metric-val">${rdPtr}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Đệm đọc BRAM rd_q</span><span class="lab-metric-val">${rdQ}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Xung playback_credit</span><span class="lab-metric-val" style="color:${creditPulse ? "var(--ok)" : "var(--ink-muted)"}">${creditPulse ? "1 (Gửi 0x4B lên PC!)" : "0"}</span></div>
      `;
      document.getElementById("l07Log").innerHTML = lastNote ||
        "Mô hình thu gọn 16 ô (thực tế trên Basys 3 là 8192 ô BRAM = ~168 ms âm thanh, cứ 256 lần đọc phát 1 xung Credit).";
    }

    document.getElementById("l07Wr").addEventListener("click", () => { step(true, false); render(); });
    document.getElementById("l07Rd").addEventListener("click", () => { step(false, true); render(); });
    document.getElementById("l07Both").addEventListener("click", () => { step(true, true); render(); });
    document.getElementById("l07Burst").addEventListener("click", () => { for (let k = 0; k < 6; k++) step(true, false); render(); });
    document.getElementById("l07Flush").addEventListener("click", () => {
      mem = Array(DEPTH).fill(null); wrPtr = 0; rdPtr = 0; count = 0; rdCnt = 0; creditPulse = false; rdQ = "0x000000";
      lastNote = "Đã kích xung <code>audio_flush</code>: xóa <code>wr_ptr = rd_ptr = count = 0</code> trong đúng 1 nhịp clock (không cần xóa từng ô BRAM!).";
      render();
    });

    render();
  };
})();
