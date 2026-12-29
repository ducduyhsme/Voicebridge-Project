/* VoiceBridge 2026 — Interactive Hardware Labs (Part 2: Lessons 08 to 13) */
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
   * LAB 08: audio_uart_streamer.v — 4-Level Priority Arbiter & 2048-clk Budget
   * ========================================================================= */
  window.VBLabs.lab08 = function (mount) {
    let reqAudio = true;
    let reqCredit = true;
    let reqCtrl = true;
    let reqStatus = true;

    mount.innerHTML = `
      <div class="lab-controls">
        <label class="lab-slider-wrap"><input type="checkbox" id="l08Aud" checked /> 1. Âm thanh Mic (3 byte = 1500 clk)</label>
        <label class="lab-slider-wrap"><input type="checkbox" id="l08Cred" checked /> 2. Credit 0x4B (500 clk)</label>
        <label class="lab-slider-wrap"><input type="checkbox" id="l08Ctrl" checked /> 3. Nút bấm/Switch (0x00..0x3F)</label>
        <label class="lab-slider-wrap"><input type="checkbox" id="l08Stat" checked /> 4. Status LCD/FIFO (0x60..0x6F)</label>
      </div>
      <div class="lab-stage" id="l08Timeline"></div>
      <div class="lab-readout-grid" id="l08Metrics"></div>
      <div class="lab-log" id="l08Log"></div>
    `;

    function render() {
      const slots = [];
      let used = 0;
      let deferred = [];

      if (reqAudio) {
        slots.push({ label: "Mic B0 (bit7=1)", clks: 500, color: "#0f766e" });
        slots.push({ label: "Mic B1", clks: 500, color: "#0d9488" });
        slots.push({ label: "Mic B2", clks: 500, color: "#14b8a6" });
        used += 1500;
      }

      let ctrlPicked = null;
      const ctrlQueue = [];
      if (reqCredit) ctrlQueue.push({ label: "Credit 0x4B", color: "#b45309", prio: "Ưu tiên 2" });
      if (reqCtrl)   ctrlQueue.push({ label: "Nút/SW 0x12", color: "#6d28d9", prio: "Ưu tiên 3" });
      if (reqStatus) ctrlQueue.push({ label: "Status 0x68", color: "#0369a1", prio: "Ưu tiên 4" });

      if (ctrlQueue.length > 0) {
        ctrlPicked = ctrlQueue[0];
        slots.push({ label: ctrlPicked.label, clks: 500, color: ctrlPicked.color });
        used += 500;
        deferred = ctrlQueue.slice(1).map((q) => `${q.label} (${q.prio})`);
      }

      const margin = 2048 - used;
      const w = 680, h = 84;
      const scale = (w - 24) / 2048;

      let svg = `<svg viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" style="max-width:100%;height:auto;display:block;">`;
      svg += `<rect x="12" y="16" width="${w - 24}" height="38" rx="5" fill="#182132" stroke="#334155" stroke-width="1.2"/>`;
      let x = 12;
      slots.forEach((sl) => {
        const bw = sl.clks * scale;
        svg += `<rect x="${x.toFixed(1)}" y="18" width="${(bw - 2).toFixed(1)}" height="34" rx="4" fill="${sl.color}"/>`;
        svg += `<text x="${(x + bw / 2).toFixed(1)}" y="39" text-anchor="middle" fill="#fff" font-size="11" font-weight="700" font-family="Consolas,monospace">${sl.label}</text>`;
        x += bw;
      });
      svg += `<text x="12" y="72" fill="#94a3b8" font-size="11" font-family="Consolas,monospace">0 clk</text>`;
      svg += `<text x="${(12 + used * scale).toFixed(1)}" y="72" text-anchor="middle" fill="#fbbf24" font-size="11" font-weight="700" font-family="Consolas,monospace">${used} clk</text>`;
      svg += `<text x="${w - 12}" y="72" text-anchor="end" fill="#4ade80" font-size="11" font-weight="700" font-family="Consolas,monospace">2048 clk (1 mẫu I2S mới!)</text>`;
      svg += `</svg>`;

      document.getElementById("l08Timeline").innerHTML = svg;
      document.getElementById("l08Metrics").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">Tổng thời gian dùng trong khung</span><span class="lab-metric-val">${used} / 2048 clock</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Khoảng trống an toàn (Margin)</span><span class="lab-metric-val" style="color:var(--ok)">+${margin} clock (${(margin * 10)} ns)</span></div>
        <div class="lab-metric"><span class="lab-metric-label">ctrl_sent_this_frame</span><span class="lab-metric-val">${ctrlPicked ? "1 (Đã khóa thêm byte điều khiển)" : "0 (Chưa gửi điều khiển)"}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Chờ sang khung sau (20.5 us)</span><span class="lab-metric-val">${deferred.length ? deferred.join(", ") : "Không có"}</span></div>
      `;
      document.getElementById("l08Log").innerHTML =
        deferred.length > 0
          ? `Vì cả 4 yêu cầu cùng đến, Arbiter ưu tiên <strong>${ctrlPicked.label}</strong> ngay sau 3 byte Mic (tổng <strong>2000 &lt; 2048</strong> clock), còn <strong>${deferred.join(" và ")}</strong> được giữ cờ pending để gửi ở khung kế tiếp (trễ chỉ 20.5 us) mà KHÔNG BAO GIỜ làm rơi mẫu âm thanh!`
          : `Băng thông luôn nằm gọn trong ngân sách <strong>2048 clock</strong> giữa hai mẫu micro (48.828 kHz). Thử tích chọn tất cả 4 ô để xem cờ <code>ctrl_sent_this_frame</code> bảo vệ khung âm thanh.`;
    }

    document.getElementById("l08Aud").addEventListener("change", (e) => { reqAudio = e.target.checked; render(); });
    document.getElementById("l08Cred").addEventListener("change", (e) => { reqCredit = e.target.checked; render(); });
    document.getElementById("l08Ctrl").addEventListener("change", (e) => { reqCtrl = e.target.checked; render(); });
    document.getElementById("l08Stat").addEventListener("change", (e) => { reqStatus = e.target.checked; render(); });

    render();
  };

  /* =========================================================================
   * LAB 09: i2s_master.v — 64-Bit Philips I2S Full-Duplex Timing Diagram
   * ========================================================================= */
  window.VBLabs.lab09 = function (mount) {
    let bitIdx = 1; // 0..63
    let sw0Right = false;

    mount.innerHTML = `
      <div class="lab-controls">
        <label class="lab-slider-wrap">
          Vị trí bit trong khung (bit_idx):
          <input type="range" id="l09Slider" min="0" max="63" value="1" style="width:200px;" />
          <strong id="l09IdxTxt">1 / 63</strong>
        </label>
        <button type="button" class="btn btn-primary" id="l09Step">+1 nhịp SCK</button>
        <button type="button" class="btn" id="l09JumpDelay">Nhảy tới Bit 0 (Trễ 1 SCK)</button>
        <button type="button" class="btn btn-accent" id="l09JumpLatch">Nhảy tới Bit 24 (Chốt mẫu!)</button>
        <label class="lab-slider-wrap"><input type="checkbox" id="l09Sw0" /> SW0 = 1 (Kênh Phải)</label>
      </div>
      <div class="lab-stage" id="l09Wave"></div>
      <div class="lab-readout-grid" id="l09Metrics"></div>
      <div class="lab-log" id="l09Log"></div>
    `;

    function render() {
      const ws = bitIdx >= 32 ? 1 : 0;
      const slot = bitIdx & 31; // 0..31
      const inData = slot >= 1 && slot <= 24;
      const isLeftHalf = ws === 0;
      const isSelectedMicHalf = (sw0Right ? !isLeftHalf : isLeftHalf);
      const isLatchBit = slot === 24 && isSelectedMicHalf;

      document.getElementById("l09IdxTxt").textContent = `${bitIdx} / 63`;
      document.getElementById("l09Slider").value = String(bitIdx);

      // Show a sliding window of 12 bits centered around bitIdx
      const winStart = Math.max(0, Math.min(52, bitIdx - 4));
      const winCount = 12;
      const cellW = 54, padL = 56, w = padL + winCount * cellW + 14, h = 136;

      let svg = `<svg viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" style="max-width:100%;height:auto;display:block;">`;
      svg += `<text x="6" y="30" fill="#38bdf8" font-size="11" font-weight="700" font-family="Consolas,monospace">WS</text>`;
      svg += `<text x="6" y="68" fill="#fbbf24" font-size="11" font-weight="700" font-family="Consolas,monospace">SCK</text>`;
      svg += `<text x="6" y="106" fill="#4ade80" font-size="11" font-weight="700" font-family="Consolas,monospace">SD</text>`;

      let wsPath = "", sckPath = "";
      for (let i = 0; i < winCount; i++) {
        const b = winStart + i;
        const x = padL + i * cellW;
        const bWs = b >= 32 ? 1 : 0;
        const bSlot = b & 31;
        const yWs = bWs ? 16 : 36;
        if (i === 0) wsPath += `M ${x} ${yWs} L ${x + cellW} ${yWs}`;
        else {
          const prevY = (b - 1) >= 32 ? 16 : 36;
          if (prevY !== yWs) wsPath += ` L ${x} ${yWs}`;
          wsPath += ` L ${x + cellW} ${yWs}`;
        }
        // SCK square pulse: low first half, high second half
        sckPath += (i === 0 ? `M ${x} 74` : ` L ${x} 74`) + ` L ${x + cellW / 2} 74 L ${x + cellW / 2} 54 L ${x + cellW} 54 L ${x + cellW} 74`;

        const isCur = b === bitIdx;
        if (isCur) {
          svg += `<rect x="${x}" y="8" width="${cellW}" height="114" fill="rgba(245,158,11,0.16)" stroke="#f59e0b" stroke-width="1.4"/>`;
        }
        let sdLbl = "PAD";
        let sdFill = "#1e293b";
        if (bSlot === 0) { sdLbl = "TRỄ"; sdFill = "#7c2d12"; }
        else if (bSlot <= 24) { sdLbl = `B${24 - bSlot}`; sdFill = "#0f766e"; }

        svg += `<rect x="${x + 3}" y="90" width="${cellW - 6}" height="24" rx="4" fill="${sdFill}" stroke="#334155"/>`;
        svg += `<text x="${x + cellW / 2}" y="106" text-anchor="middle" fill="#fff" font-size="10.5" font-weight="700" font-family="Consolas,monospace">${sdLbl}</text>`;
        svg += `<text x="${x + cellW / 2}" y="130" text-anchor="middle" fill="${isCur ? "#fbbf24" : "#94a3b8"}" font-size="10.5" font-family="Consolas,monospace">${b}</text>`;
      }
      svg += `<path d="${wsPath}" fill="none" stroke="#38bdf8" stroke-width="2.2"/>`;
      svg += `<path d="${sckPath}" fill="none" stroke="#fbbf24" stroke-width="2"/>`;
      svg += `</svg>`;

      document.getElementById("l09Wave").innerHTML = svg;
      document.getElementById("l09Metrics").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">Kênh hiện tại (WS)</span><span class="lab-metric-val">${ws} (${ws ? "Kênh Phải 32..63" : "Kênh Trái 0..31"})</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Vị trí trong kênh (slot)</span><span class="lab-metric-val">${slot} / 31</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Thu Mic (sck_rise)</span><span class="lab-metric-val">${inData && isSelectedMicHalf ? `Đọc bit B${24 - slot}${isLatchBit ? " -> CHỐT!" : ""}` : "Không thu (padding/kênh kia)"}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Phát Loa TX (sck_fall)</span><span class="lab-metric-val">${inData ? `Xuất bit B${24 - slot} ra MAX98357A` : "Xuất bit 0 (trễ / đệm)"}</span></div>
      `;

      let explain = "";
      if (slot === 0) {
        explain = "<strong>Bit 0 (hoặc 32): Độ trễ 1 SCK chuẩn Philips I2S!</strong> Ngay sau khi <code>WS</code> đảo mức, MSB chưa xuất hiện ngay mà phải chờ đúng 1 chu kỳ SCK rồi mới bắt đầu ở bit 1 (hoặc 33).";
      } else if (isLatchBit) {
        explain = "<strong>Khoảnh khắc vàng (Bit 24 / 56):</strong> 23 bit trước đang nằm trong <code>rx_shift[22:0]</code>, bit cuối cùng vừa vào ở <code>sd_sync[1]</code> -> ghép <code>{rx_shift[22:0], sd_sync[1]}</code> chốt trọn mẫu 24-bit và bật <code>rx_valid = 1</code>!";
      } else if (inData) {
        explain = `Đang truyền dữ liệu 24-bit (MSB trước): bit hiện tại là <strong>B${24 - slot}</strong>. Cả thu Mic (INMP441) và phát Loa (MAX98357A) diễn ra <strong>song công</strong> trên cùng một nhịp SCK 3.125 MHz.`;
      } else {
        explain = `Bit <strong>${slot}</strong> nằm trong 7 bit đệm (padding 25..31) vì chuẩn I2S dùng khung 32-bit mỗi kênh trong khi dữ liệu âm thanh là 24-bit.`;
      }
      document.getElementById("l09Log").innerHTML = explain;
    }

    document.getElementById("l09Slider").addEventListener("input", (e) => { bitIdx = parseInt(e.target.value, 10); render(); });
    document.getElementById("l09Step").addEventListener("click", () => { bitIdx = (bitIdx + 1) & 63; render(); });
    document.getElementById("l09JumpDelay").addEventListener("click", () => { bitIdx = 0; render(); });
    document.getElementById("l09JumpLatch").addEventListener("click", () => { bitIdx = sw0Right ? 56 : 24; render(); });
    document.getElementById("l09Sw0").addEventListener("change", (e) => { sw0Right = e.target.checked; render(); });

    render();
  };

  /* =========================================================================
   * LAB 10: i2c_master.v — Open-Drain 1'bz + 4-Phase I2C + 9-SCL Bus Recovery
   * ========================================================================= */
  window.VBLabs.lab10 = function (mount) {
    let fpgaOe = false;   // true = pull low (0V), false = High-Z (1'bz)
    let slavePull = false;
    let fsmStep = 0;
    let ackMissing = false;
    let recovering = false;
    let recClks = 0;

    const TX_STEPS = [
      { state: "S_IDLE",  desc: "Bus rảnh: cả SCL và SDA đều thả 1'bz -> điện trở kéo lên giữ mức 3.3V (1)." },
      { state: "S_START", desc: "Điều kiện START: SCL đang ở mức Cao (1), kéo SDA xuống 0V (sda_oe = 1)." },
      { state: "S_BIT (Addr)", desc: "Gửi 7-bit địa chỉ 0x27 + bit Write (0) theo 4 pha mỗi bit (100 kHz = 250 clock/pha)." },
      { state: "S_ACK (Addr)", desc: "FPGA thả SDA = 1'bz để chip LCD kéo SDA xuống 0V (ACK). Nếu SDA vẫn 1 -> báo ack_err = 1!" },
      { state: "S_BIT (Data)", desc: "Tái sử dụng chính trạng thái S_BIT (đổi byte_phase = 1) để gửi 8 bit dữ liệu PCF8574." },
      { state: "S_STOP",  desc: "Điều kiện STOP: thả SCL lên 1 trước, rồi mới thả SDA từ 0 lên 1 -> kết thúc gói tin, bật done = 1." }
    ];

    mount.innerHTML = `
      <div style="font-weight:700;margin-bottom:8px;">1. Thí nghiệm dây Open-Drain (<code>assign sda = sda_oe ? 1'b0 : 1'bz;</code>)</div>
      <div class="lab-controls">
        <button type="button" class="btn" id="l10FpgaOe">FPGA sda_oe = 0 (Thả 1'bz)</button>
        <button type="button" class="btn" id="l10SlavePull">Chip LCD kéo ACK = 0 (Không kéo)</button>
      </div>
      <div class="lab-readout-grid" id="l10OdReadout"></div>

      <div style="border-top:1px solid var(--border);margin-top:14px;padding-top:14px;">
        <div style="font-weight:700;margin-bottom:8px;">2. Mô phỏng giao dịch I2C 100 kHz &amp; Cứu kẹt bus 9 xung SCL</div>
        <div class="lab-controls">
          <button type="button" class="btn btn-primary" id="l10Step">Chạy bước FSM tiếp theo</button>
          <label class="lab-slider-wrap"><input type="checkbox" id="l10Nack" /> Giả lập không có LCD (NACK)</label>
          <button type="button" class="btn btn-accent" id="l10Recover">Giả lập kẹt bus SDA=0 -> Cứu 9 xung SCL!</button>
          <button type="button" class="btn" id="l10Reset">Đặt lại</button>
        </div>
        <div class="fsm-pills" id="l10Fsm"></div>
        <div class="lab-log" id="l10Log"></div>
      </div>
    `;

    function render() {
      const busLevel = (fpgaOe || slavePull) ? 0 : 1;
      document.getElementById("l10FpgaOe").textContent = fpgaOe ? "FPGA sda_oe = 1 (Kéo xuống 0V)" : "FPGA sda_oe = 0 (Thả 1'bz)";
      document.getElementById("l10FpgaOe").className = fpgaOe ? "btn btn-accent" : "btn";
      document.getElementById("l10SlavePull").textContent = slavePull ? "Chip LCD đang kéo SDA = 0V" : "Chip LCD thả SDA (1'bz)";
      document.getElementById("l10SlavePull").className = slavePull ? "btn btn-accent" : "btn";

      document.getElementById("l10OdReadout").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">Trạng thái chân FPGA</span><span class="lab-metric-val">${fpgaOe ? "0V (MOSFET dẫn xuống GND)" : "1'bz (Ngắt lái, an toàn!)"}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Điện áp thực trên dây SDA</span><span class="lab-metric-val" style="color:${busLevel ? "var(--ok)" : "var(--accent)"}">${busLevel ? "3.3V (Mức 1 nhờ Pull-up)" : "0V (Mức 0)"}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">Nguy cơ chập nguồn?</span><span class="lab-metric-val" style="color:var(--ok)">KHÔNG (không ai đẩy 3.3V cứng!)</span></div>
      `;

      const pills = ["S_IDLE", "S_START", "S_BIT (Addr)", "S_ACK (Addr)", "S_BIT (Data)", "S_STOP", "S_REC_CLK"];
      const activeName = recovering ? "S_REC_CLK" : TX_STEPS[fsmStep].state;
      document.getElementById("l10Fsm").innerHTML = pills.map((p) =>
        `<span class="fsm-pill${p === activeName ? " active" : ""}">${p}</span>`
      ).join("");

      const logEl = document.getElementById("l10Log");
      if (recovering) {
        logEl.innerHTML = `<strong>Chế độ cứu bus (S_REC_CLK):</strong> Chip LCD bị kẹt giữ <code>SDA = 0</code> do reset giữa chừng. FPGA giữ <code>sda_oe = 0</code> và tự phát <strong>${recClks}/9 xung SCL</strong> để ép chip LCD xả nốt các bit dang dở rồi tự nhả dây <code>SDA</code> về 3.3V!`;
      } else {
        let extra = "";
        if (fsmStep === 3 && ackMissing) {
          extra = " <strong style='color:var(--err);'>Phát hiện NACK (SDA=1)! Đặt ack_err = 1 và nhảy thẳng tới S_STOP để lcd1602_i2c chuyển sang thử địa chỉ 0x3F.</strong>";
        }
        logEl.innerHTML = `<strong>${TX_STEPS[fsmStep].state}:</strong> ${TX_STEPS[fsmStep].desc}${extra}`;
      }
    }

    document.getElementById("l10FpgaOe").addEventListener("click", () => { fpgaOe = !fpgaOe; render(); });
    document.getElementById("l10SlavePull").addEventListener("click", () => { slavePull = !slavePull; render(); });
    document.getElementById("l10Nack").addEventListener("change", (e) => { ackMissing = e.target.checked; render(); });
    document.getElementById("l10Step").addEventListener("click", () => {
      recovering = false;
      if (fsmStep === 3 && ackMissing) fsmStep = 5;
      else fsmStep = (fsmStep + 1) % TX_STEPS.length;
      render();
    });
    document.getElementById("l10Recover").addEventListener("click", () => {
      recovering = true;
      recClks = recClks < 9 ? recClks + 1 : 9;
      slavePull = recClks < 9;
      fpgaOe = false;
      render();
    });
    document.getElementById("l10Reset").addEventListener("click", () => {
      fpgaOe = false; slavePull = false; fsmStep = 0; recovering = false; recClks = 0; render();
    });

    render();
  };

  /* =========================================================================
   * LAB 11: lcd1602_i2c.v — Virtual 16x2 LCD, Auto-Probe 0x27->0x3F & Double-Buffer
   * ========================================================================= */
  window.VBLabs.lab11 = function (mount) {
    let hwAddr = "0x27"; // "0x27", "0x3F", "none"
    let probeResult = "0x27";
    let lcdOk = true;
    let dispL0 = "VoiceBridge 2026";
    let dispL1 = "Ready - Basys 3 ";
    let stageL0 = dispL0;
    let stageL1 = dispL1;
    let stagedDiff = false;

    function pad16(s) { return (s + "                ").slice(0, 16); }

    mount.innerHTML = `
      <div class="lab-controls">
        <label class="lab-slider-wrap">
          Giả lập địa chỉ phần cứng LCD:
          <select id="l11HwAddr" class="lab-input" style="min-height:30px;padding:3px 8px;">
            <option value="0x27">Module PCF8574 tại 0x27</option>
            <option value="0x3F">Module PCF8574A tại 0x3F</option>
            <option value="none">Rút dây I2C (NACK cả 2)</option>
          </select>
        </label>
        <button type="button" class="btn btn-primary" id="l11Probe">Chạy tự dò địa chỉ (0x27 -> 0x3F)</button>
      </div>
      <div class="lab-controls">
        <input type="text" id="l11In0" class="lab-input" maxlength="16" value="Hello Jury 2026!" aria-label="Dòng 0 LCD" style="width:190px;" />
        <input type="text" id="l11In1" class="lab-input" maxlength="16" value="FPGA Audio Ready" aria-label="Dòng 1 LCD" style="width:190px;" />
        <button type="button" class="btn" id="l11Stage">1. Ghi vào stage_mem (chưa commit)</button>
        <button type="button" class="btn btn-accent" id="l11Commit">2. Kích xung lcd_commit!</button>
      </div>
      <div class="lab-stage" style="display:flex;flex-wrap:wrap;align-items:center;gap:18px;">
        <div class="lcd-screen" id="l11Screen"></div>
        <div style="flex:1;min-width:210px;" id="l11NibbleBox"></div>
      </div>
      <div class="lab-readout-grid" id="l11Metrics"></div>
      <div class="lab-log" id="l11Log"></div>
    `;

    function render(msg) {
      const scr = document.getElementById("l11Screen");
      scr.className = lcdOk ? "lcd-screen" : "lcd-screen off";
      scr.textContent = lcdOk ? `${pad16(dispL0)}\n${pad16(dispL1)}` : "                \n                ";

      const ch = pad16(dispL0).charCodeAt(0);
      const hiNib = (ch >> 4) & 0xF;
      const pcfEn1 = (hiNib << 4) | 0b1101; // BL=1, EN=1, RW=0, RS=1
      const pcfEn0 = (hiNib << 4) | 0b1001; // BL=1, EN=0, RW=0, RS=1
      document.getElementById("l11NibbleBox").innerHTML = `
        <div style="color:#94a3b8;font-size:0.78rem;margin-bottom:4px;">Đóng gói PCF8574 cho ký tự đầu <code>'${esc(pad16(dispL0)[0])}' (${hex(ch, 2)})</code>:</div>
        <div style="font-size:0.82rem;line-height:1.6;">
          1) Nibble cao (EN=0): <code>${hex(pcfEn0, 2)}</code> (8'b${bin(pcfEn0, 8)})<br/>
          2) Chốt xung (EN=1): <code style="color:#fbbf24;">${hex(pcfEn1, 2)}</code> (8'b${bin(pcfEn1, 8)})<br/>
          3) Hạ xung  (EN=0): <code>${hex(pcfEn0, 2)}</code> -> HD44780 chốt 4 bit cao!
        </div>
      `;

      document.getElementById("l11Metrics").innerHTML = `
        <div class="lab-metric"><span class="lab-metric-label">Địa chỉ đang dùng</span><span class="lab-metric-val">${lcdOk ? probeResult : "Không thấy (Đang thử lại)"}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">LED15 trên Basys 3 (lcd_ok)</span><span class="lab-metric-val" style="color:${lcdOk ? "var(--ok)" : "var(--err)"}">${lcdOk ? "1 (Sáng xanh OK)" : "0 (Tắt - Lỗi I2C)"}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">stage_mem (bộ đệm nháp)</span><span class="lab-metric-val">${stagedDiff ? "Đang giữ bản nháp mới" : "Trùng với màn hình"}</span></div>
        <div class="lab-metric"><span class="lab-metric-label">disp_mem (đang hiển thị)</span><span class="lab-metric-val">${esc(dispL0.trim() || "(trống)")}</span></div>
      `;

      document.getElementById("l11Log").innerHTML = msg ||
        "Thử sửa chữ ở 2 ô nhập -> bấm <strong>1. Ghi vào stage_mem</strong>: màn hình LCD vẫn yên tĩnh không bị xé dòng! Chỉ khi bấm <strong>2. Kích xung lcd_commit</strong> thì 32 byte mới đồng loạt chuyển sang <code>disp_mem</code>.";
    }

    document.getElementById("l11HwAddr").addEventListener("change", (e) => { hwAddr = e.target.value; });
    document.getElementById("l11Probe").addEventListener("click", () => {
      if (hwAddr === "0x27") {
        lcdOk = true; probeResult = "0x27";
        render("Thử gửi địa chỉ <strong>0x27</strong> -> Nhận ACK ngay lập tức! Bật <code>lcd_ok = 1</code> (LED15 sáng) và chạy 9 bước khởi tạo HD44780 4-bit.");
      } else if (hwAddr === "0x3F") {
        lcdOk = true; probeResult = "0x3F";
        render("Thử <strong>0x27</strong> -> bị NACK (<code>ack_err = 1</code>) -> tự đổi sang <strong>0x3F</strong> -> Nhận ACK! Không cần sửa code hay biên dịch lại bitstream.");
      } else {
        lcdOk = false; probeResult = "none";
        render("Cả <strong>0x27</strong> lẫn <strong>0x3F</strong> đều NACK -> tắt <code>LED15 (lcd_ok = 0)</code> và vào chế độ ngủ chờ ~250 ms rồi tự thử lại (hỗ trợ cắm nóng dây I2C!).");
      }
    });

    document.getElementById("l11Stage").addEventListener("click", () => {
      stageL0 = pad16(document.getElementById("l11In0").value);
      stageL1 = pad16(document.getElementById("l11In1").value);
      stagedDiff = true;
      render("Đã nạp 32 byte vào <strong>stage_mem</strong>. Quan sát màn hình xanh phía trên: chữ cũ vẫn nguyên vẹn 100%, không hề bị nhấp nháy hay trộn chữ cũ với chữ mới!");
    });

    document.getElementById("l11Commit").addEventListener("click", () => {
      stageL0 = pad16(document.getElementById("l11In0").value);
      stageL1 = pad16(document.getElementById("l11In1").value);
      dispL0 = stageL0;
      dispL1 = stageL1;
      stagedDiff = false;
      render("Xung <code>lcd_commit = 1</code> kích hoạt! Toàn bộ 32 byte từ <code>stage_mem</code> chuyển gọn sang <code>disp_mem</code> và FSM ghi đè trực tiếp bằng lệnh đặt con trỏ <code>0x80</code>/<code>0xC0</code> (không gọi Clear Display 0x01 nên hoàn toàn không chớp!).");
    });

    render();
  };

  /* =========================================================================
   * LAB 12: voicebridge_top.v & voicebridge_basys3.xdc — Interactive Pin Explorer
   * ========================================================================= */
  window.VBLabs.lab12 = function (mount) {
    const SUBSYSTEMS = [
      {
        id: "clk", name: "Clock 100 MHz & Reset",
        pins: "clk = W5 (100 MHz), btnC = U18 (Reset)",
        inst: "Mạch Power-On Reset: reg [1:0] rst_sync = 2'b11;",
        xdc: "create_clock -period 10.000 -name sys_clk_pin [get_ports clk]",
        note: "Khởi tạo rst_sync = 2'b11 giúp toàn mạch tự reset sạch 2 chu kỳ ngay khi vừa nạp bitstream mà không cần tay người bấm BTNC."
      },
      {
        id: "mic", name: "Pmod JA trên: Micro INMP441",
        pins: "JA1=J1 (SCK), JA2=L2 (WS), JA3=J2 (SD, PULLDOWN), JA4=G2 (L/R)",
        inst: "u_i2s (i2s_master) + u_vu_mic (vu_meter)",
        xdc: "set_property PULLDOWN true [get_ports i2s_sd_in]",
        note: "Bật PULLDOWN nội cho chân SD giúp khi chưa cắm micro, dữ liệu vào là 0 (im lặng) thay vì nhiễu rít làm sáng loạn 7 đèn LED0..6."
      },
      {
        id: "spk", name: "Pmod JA dưới: Ampli MAX98357A",
        pins: "JA7=H1 (BCLK), JA8=K2 (LRC), JA9=H2 (DIN), JA10=G3 (SD)",
        inst: "u_i2s (i2s_master) + u_player (audio_player) + u_vu_spk (vu_meter)",
        xdc: "set_property IOSTANDARD LVCMOS33 [get_ports {amp_bclk amp_lrc amp_din amp_sd}]",
        note: "amp_sd = ~rst bật ampli tự động; amp_bclk và amp_lrc dùng chung xung SCK/WS với micro để cả hệ thống đồng bộ tuyệt đối ở 48.828 kHz."
      },
      {
        id: "lcd", name: "Pmod JB trên: LCD1602 I2C",
        pins: "JB1=A14 (SCL, PULLUP), JB2=A16 (SDA, PULLUP)",
        inst: "u_lcd (lcd1602_i2c -> i2c_master) qua cổng inout",
        xdc: "set_property PULLUP true [get_ports {i2c_scl i2c_sda}]",
        note: "assign i2c_scl = scl_oe ? 1'b0 : 1'bz; Vivado tự suy ra phần tử IOBUF hai chiều an toàn cho chuẩn Open-Drain."
      },
      {
        id: "uart", name: "USB-UART 2 Mbaud (PC)",
        pins: "uart_rxd = B18 (PC -> FPGA), uart_txd = A18 (FPGA -> PC)",
        inst: "u_player (chứa uart_rx + uart_rx_demux) & u_streamer (chứa uart_tx)",
        xdc: "set_false_path -from [get_ports uart_rxd]",
        note: "Đường USB-UART nối qua chip cầu FT2232H tích hợp sẵn trên Basys 3, cho phép chạy tới 2,000,000 baud ổn định chỉ qua 1 sợi cáp micro-USB."
      },
      {
        id: "leds", name: "16 LED & 4 LED 7 đoạn",
        pins: "led[0..6]=VU Mic, led[8..14]=VU Loa, led[15]=LCD OK; seg[6:0], an[3:0], dp",
        inst: "u_vu_mic, u_vu_spk, u_seven_seg (seven_seg_ctrl)",
        xdc: "set_false_path -to [get_ports {led[*] seg[*] an[*] dp}]",
        note: "Tất cả LED và LED 7 đoạn đều được gắn set_false_path vì mắt người không bao giờ phân biệt độ trễ nanô-giây, giúp Vivado tập trung tối ưu timing cho lõi âm thanh."
      },
      {
        id: "io", name: "4 Nút bấm & 4 Công tắc gạt",
        pins: "btnU=T18, btnD=U17, btnL=W19, btnR=T17; sw[0]=V17, sw[1]=V16, sw[2]=W16, sw[3]=W17",
        inst: "8 bản sao của debounce.v (COUNT_MAX = 1_000_000)",
        xdc: "set_false_path -from [get_ports {btnU btnD btnL btnR sw[*]}]",
        note: "SW0 chọn kênh L/R cho micro INMP441, SW1 chọn Auto-VAD/Thủ công; toàn bộ trạng thái 8 nút/switch được audio_uart_streamer gửi lên Web UI."
      }
    ];

    let selected = "mic";

    mount.innerHTML = `
      <div class="lab-controls" id="l12Btns"></div>
      <div class="lab-stage" id="l12Detail"></div>
    `;

    function render() {
      const btns = document.getElementById("l12Btns");
      btns.innerHTML = "";
      SUBSYSTEMS.forEach((s) => {
        const b = document.createElement("button");
        b.type = "button";
        b.className = s.id === selected ? "btn btn-primary" : "btn";
        b.textContent = s.name;
        b.addEventListener("click", () => { selected = s.id; render(); });
        btns.appendChild(b);
      });

      const cur = SUBSYSTEMS.find((s) => s.id === selected) || SUBSYSTEMS[0];
      document.getElementById("l12Detail").innerHTML = `
        <div style="color:#2dd4bf;font-weight:700;font-size:1rem;margin-bottom:8px;">${esc(cur.name)}</div>
        <div style="margin-bottom:6px;"><span style="color:#94a3b8;">Chân vật lý Basys 3:</span> <span style="color:#fbbf24;">${esc(cur.pins)}</span></div>
        <div style="margin-bottom:6px;"><span style="color:#94a3b8;">Module trong voicebridge_top.v:</span> <span>${esc(cur.inst)}</span></div>
        <div style="margin-bottom:8px;"><span style="color:#94a3b8;">Ràng buộc chính trong .xdc:</span> <span style="color:#9be084;">${esc(cur.xdc)}</span></div>
        <div style="padding-top:8px;border-top:1px solid #263144;color:#cbd5e1;font-family:var(--font-sans);">${esc(cur.note)}</div>
      `;
    }

    render();
  };

  /* =========================================================================
   * LAB 13: 5 Testbenches — Virtual xsim Runner & Assertion Explorer
   * ========================================================================= */
  window.VBLabs.lab13 = function (mount) {
    const TESTS = [
      {
        name: "tb_i2s_master",
        file: "fpga/sim/tb_i2s_master.v",
        steps: [
          "[0 ns] Khởi tạo clock 100 MHz (#5 clk = ~clk) và giữ rst = 1 trong 4 chu kỳ.",
          "[10 us] Giả lập micro INMP441 đẩy mẫu 24-bit 0x3A5C71 với đúng độ trễ 1 nhịp SCK sau cạnh WS.",
          "[21 us] Kiểm tra rx_valid == 1: so sánh rx_sample === 24'h3A5C71 -> KHỚP 100%!",
          "[41 us] Kiểm tra luồng phát TX ra MAX98357A trên cả 2 kênh Trái & Phải -> KHỚP 100%!",
          "PASS: tb_i2s_master (exit code 0)"
        ]
      },
      {
        name: "tb_audio_player",
        file: "fpga/sim/tb_audio_player.v",
        steps: [
          "[0 ns] Nạp chuỗi byte UART 2 Mbaud giả lập (3 byte gói Audio có bit[7]=1 ở đầu).",
          "[15 us] Kiểm tra uart_rx_demux giải mã đúng 21-bit -> 24-bit và đẩy vào BRAM FIFO.",
          "[30 us] Bơm lệnh Status 0x7C, Latency 0x7B và Flush 0x7F -> kiểm tra FIFO về count=0 tức thì.",
          "[120 us] Đọc đủ ngưỡng Credit -> xác nhận xung playback_credit bật đúng 1 chu kỳ clock!",
          "PASS: tb_audio_player (exit code 0)"
        ]
      },
      {
        name: "tb_audio_uart_streamer",
        file: "fpga/sim/tb_audio_uart_streamer.v",
        steps: [
          "[0 ns] Cấp đồng thời mẫu Mic + xung Credit 0x4B + nhấn nút BTNU để kiểm tra Arbiter 4 cấp.",
          "[18 us] Bộ giải mã UART RX trong testbench bắt đủ 3 byte Mic (bit7=1,0,0) -> tái tạo đúng mẫu gốc.",
          "[23 us] Byte thứ 4 nhận được là 0x4B (Credit ưu tiên cao hơn Nút bấm) và tổng thời gian < 2048 clk!",
          "[43 us] Sang khung kế tiếp nhận tiếp byte trạng thái Nút bấm không bị thất lạc.",
          "PASS: tb_audio_uart_streamer (exit code 0)"
        ]
      },
      {
        name: "tb_lcd1602_i2c",
        file: "fpga/sim/tb_lcd1602_i2c.v",
        steps: [
          "[0 ns] Dùng dây kéo lên tri1 scl, sda giả lập điện trở pull-up 3.3V ngoài đời thực.",
          "[50 us] Mô hình Slave I2C cố tình BỎ QUA 0x27 (trả NACK) và chỉ ACK tại 0x3F!",
          "[140 us] Quan sát DUT tự động chuyển từ 0x27 sang 0x3F, chạy đủ 9 bước khởi tạo HD44780 và bật lcd_ok = 1.",
          "[320 us] Ghi 32 ký tự mới + lcd_commit -> xác nhận Slave I2C nhận đủ đúng mã ASCII trên cả 2 dòng.",
          "PASS: tb_lcd1602_i2c (exit code 0)"
        ]
      },
      {
        name: "tb_voicebridge_top",
        file: "fpga/sim/tb_voicebridge_top.v",
        steps: [
          "[0 ns] Ghép toàn bộ voicebridge_top.v với COUNT_MAX=4 để mô phỏng siêu nhanh.",
          "[35 us] Kiểm tra Power-On Reset tự nhả sạch, amp_sd = 1, led[15] bật khi LCD ACK.",
          "[95 us] Bơm tiếng nói vào chân i2s_sd_in -> xác nhận gói UART chạy ra chân uart_txd và đèn VU Mic sáng!",
          "[180 us] Bơm gói Audio + LCD + Status vào uart_rxd -> xác nhận âm thanh phát ra amp_din và 7-seg cập nhật!",
          "PASS: tb_voicebridge_top (exit code 0)"
        ]
      }
    ];

    let curIdx = 0;
    let shownSteps = 1;

    mount.innerHTML = `
      <div class="lab-controls" id="l13Tabs"></div>
      <div class="lab-controls">
        <button type="button" class="btn btn-primary" id="l13Step">Chạy +1 bước mô phỏng</button>
        <button type="button" class="btn btn-accent" id="l13RunAll">Chạy trọn bộ Testbench này</button>
        <button type="button" class="btn" id="l13Reset">Chạy lại từ 0 ns</button>
      </div>
      <div class="lab-stage" id="l13Console" style="min-height:132px;line-height:1.65;"></div>
      <div class="lab-log">Ghi chú: Đây là kịch bản minh họa từng bước kiểm chứng đúng với 5 file trong <code>fpga/sim/</code>. Để chạy thật trên máy có Vivado 2025.2, chạy lệnh <code>powershell -ExecutionPolicy Bypass -File fpga\\tcl\\run_sims.ps1</code>.</div>
    `;

    function render() {
      const tabs = document.getElementById("l13Tabs");
      tabs.innerHTML = "";
      TESTS.forEach((t, i) => {
        const b = document.createElement("button");
        b.type = "button";
        b.className = i === curIdx ? "btn btn-primary" : "btn";
        b.textContent = t.name;
        b.addEventListener("click", () => { curIdx = i; shownSteps = 1; render(); });
        tabs.appendChild(b);
      });

      const cur = TESTS[curIdx];
      const lines = cur.steps.slice(0, shownSteps).map((line) => {
        const isPass = line.startsWith("PASS:");
        return `<div style="color:${isPass ? "#4ade80" : "#e2e8f0"};font-weight:${isPass ? "700" : "400"};">${esc(line)}</div>`;
      }).join("");
      document.getElementById("l13Console").innerHTML =
        `<div style="color:#94a3b8;margin-bottom:6px;">File: ${esc(cur.file)} (Bước ${shownSteps}/${cur.steps.length})</div>` + lines;
    }

    document.getElementById("l13Step").addEventListener("click", () => {
      const max = TESTS[curIdx].steps.length;
      shownSteps = shownSteps < max ? shownSteps + 1 : 1;
      render();
    });
    document.getElementById("l13RunAll").addEventListener("click", () => {
      shownSteps = TESTS[curIdx].steps.length;
      render();
    });
    document.getElementById("l13Reset").addEventListener("click", () => { shownSteps = 1; render(); });

    render();
  };
})();
