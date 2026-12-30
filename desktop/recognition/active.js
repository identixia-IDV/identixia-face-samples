/* Active liveness view for the Identixia web workspace, on the server-verified IdentixiaLiveness client. */
window.IxActive = {
 mount(root, {verdict, pct, bar, json}) {
  const NS = "http://www.w3.org/2000/svg";
  const h = (tag, attrs = {}, ...kids) => { const n = document.createElement(tag); for (const [k, v] of Object.entries(attrs)) { if (k === "class") n.className = v; else if (k.startsWith("on")) n[k] = v; else n.setAttribute(k, v); } n.append(...kids); return n; };
  const s = (tag, attrs = {}) => { const n = document.createElementNS(NS, tag); for (const [k, v] of Object.entries(attrs)) n.setAttribute(k, v); return n; };
  if (!document.getElementById("ixl-style")) document.head.append(h("style", {id: "ixl-style"}, `
.ixl{display:grid;grid-template-columns:minmax(0,1.2fr) minmax(0,1fr);gap:20px;align-items:start}
@media(max-width:860px){.ixl{grid-template-columns:1fr}}
.ixl-stage{position:relative;aspect-ratio:3/4;width:min(100%,calc(72vh * 3 / 4));max-height:72vh;margin:0 auto;border-radius:22px;overflow:hidden;background:radial-gradient(120% 90% at 50% 10%,#0b2a6b,#06143a);box-shadow:0 18px 40px rgba(6,20,58,.25)}
.ixl-stage video{position:absolute;inset:0;width:100%;height:100%;object-fit:cover;transform:scaleX(-1)}
.ixl [hidden]{display:none!important}
.ixl-stage>svg,.ixl-stage>canvas.ixl-guide{position:absolute;inset:0;width:100%;height:100%;pointer-events:none}
.ixl-idle{position:absolute;inset:0;display:grid;place-items:center;text-align:center;color:#cfe0ff;padding:2rem}
.ixl-idle b{display:block;font-size:1.3rem;color:#fff;margin:.8rem 0 .3rem}
.ixl-prompt{position:absolute;left:50%;bottom:6%;transform:translateX(-50%);display:flex;align-items:center;gap:.6rem;max-width:88%;padding:.7rem 1.1rem;border-radius:999px;background:rgba(6,20,58,.72);backdrop-filter:blur(8px);color:#fff;font-weight:650;font-size:clamp(1rem,2.4vw,1.25rem);text-align:center;transition:background .2s}
.ixl-prompt.warn{background:rgba(176,32,32,.82)}.ixl-prompt.ok{background:rgba(12,107,61,.85)}
.ixl-prompt svg{position:static;width:1.6em;height:1.6em;flex:none}
.ixl-top{position:absolute;top:4%;left:50%;transform:translateX(-50%);display:flex;gap:.4rem}
.ixl-top i{width:2.2rem;height:.35rem;border-radius:999px;background:rgba(255,255,255,.28)}.ixl-top i.done{background:#22d39a}.ixl-top i.now{background:#38bdf8}
.ixl-steps{list-style:none;padding:0;margin:0 0 1rem;display:grid;gap:.5rem}
.ixl-steps li{display:flex;align-items:center;gap:.7rem;padding:.7rem .9rem;border-radius:14px;background:#f4f7fd;border:1px solid #dbe6f3;color:#4d6681;font-weight:600}
.ixl-steps li span{width:1.8rem;height:1.8rem;border-radius:50%;display:grid;place-items:center;background:#e3ebf6;color:#264566;font-size:.85rem;flex:none}
.ixl-steps li.now{border-color:#0a52d6;background:#eef4ff;color:#06143a}.ixl-steps li.now span{background:#0a52d6;color:#fff}
.ixl-steps li.done{color:#0c6b3d;background:#effaf4;border-color:#b5e6cb}.ixl-steps li.done span{background:#0e9f6e;color:#fff}
.ixl-steps li.fail{color:#9b1c1c;background:#fdeeee;border-color:#f2c2c2}.ixl-steps li.fail span{background:#d63f3f;color:#fff}
.ixl-note{font-size:.85rem;color:#4d6681;line-height:1.5}
.ixl-token{font:12px/1.4 ui-monospace,monospace;word-break:break-all;background:#f4f7fd;border:1px solid #dbe6f3;border-radius:10px;padding:.6rem .7rem;margin:.4rem 0}
.ixl-intro{background:#fff;border:1px solid #e1e7f2;border-radius:24px;padding:22px;box-shadow:0 6px 24px rgba(11,27,58,.06)}
.ixl-intro h2{margin:0;font-size:1.35rem;letter-spacing:-.02em}
.ixl-intro .lead{margin:.2rem 0 1rem;color:#4d6681}
.ixl-intro ol{list-style:none;padding:0;margin:0 0 1.1rem;display:grid;gap:.75rem}
.ixl-intro li{display:flex;gap:.75rem;align-items:flex-start}
.ixl-intro li i{width:26px;height:26px;border-radius:50%;display:grid;place-items:center;background:#e8f0ff;color:#0a52d6;font-style:normal;font-weight:700;font-size:.8rem;flex:none}
.ixl-intro li b{display:block;font-size:.95rem}
.ixl-intro li span{display:block;color:#4d6681;font-size:.82rem;margin-top:2px}
.ixl .btn.primary{width:100%}
`));

  const GLYPHS = {
   "turn-left": "M15 6l-6 6 6 6", "turn-right": "M9 6l6 6-6 6", "look-up": "M6 15l6-6 6 6", "look-down": "M6 9l6 6 6-6",
   "circle-clockwise": "M12 4a8 8 0 1 1-7.4 5M4 4v5h5", "circle-counterclockwise": "M12 4a8 8 0 1 0 7.4 5M20 4v5h-5",
   blink: "M2 12s3.6-6 10-6 10 6 10 6-3.6 6-10 6S2 12 2 12zM12 9.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z",
   smile: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM8 14s1.5 2.5 4 2.5 4-2.5 4-2.5M9 9.5h.01M15 9.5h.01",
   mouth: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM9 9.5h.01M15 9.5h.01M10 13.5h4v3.5h-4z",
  };
  const NAMES = {"turn-left": "Turn left", "turn-right": "Turn right", "look-up": "Look up", "look-down": "Look down",
   "circle-clockwise": "Head circle", "circle-counterclockwise": "Head circle", blink: "Blink", smile: "Smile", mouth: "Open mouth"};
  const WARN = new Set(["no_face", "multiple_faces", "keep_in_oval", "failed"]);
  const glyph = id => { const svg = s("svg", {viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", "stroke-width": "2.2", "stroke-linecap": "round", "stroke-linejoin": "round"}); svg.append(s("path", {d: GLYPHS[id] || ""})); return svg; };

  const video = h("video", {autoplay: "", playsinline: "", muted: ""});
  video.muted = true;
  const overlay = s("svg", {preserveAspectRatio: "none"});
  const mask = s("path", {fill: "rgba(6,20,58,.62)", "fill-rule": "evenodd"});
  const track = s("path", {fill: "none", stroke: "rgba(255,255,255,.35)", "stroke-width": "5", "vector-effect": "non-scaling-stroke"});
  const ring = s("path", {fill: "none", stroke: "#38bdf8", "stroke-width": "7", "stroke-linecap": "round", "vector-effect": "non-scaling-stroke", pathLength: "100", "stroke-dasharray": "0 100", style: "transition:stroke-dasharray .25s,stroke .2s"});
  const fx = h("canvas", {class: "ixl-guide"});
  overlay.append(mask, track, ring);
  const prompt = h("div", {class: "ixl-prompt", role: "status", "aria-live": "polite"});
  const top = h("div", {class: "ixl-top"});
  const idle = h("div", {class: "ixl-idle"}, h("div", {},
   (() => { const g = glyph("smile"); g.style.cssText = "width:3.2rem;height:3.2rem;color:#38bdf8"; return g; })(),
   h("b", {}, "Live face check"), h("span", {}, "Position your face in the oval and follow the prompts. Each check uses different random actions.")));
  const stage = h("div", {class: "ixl-stage", style: "aspect-ratio:3/4"}, video, overlay, fx, top, prompt, idle);
  prompt.hidden = true;
  stage.hidden = true;
  const button = h("button", {class: "btn primary"}, "Start liveness check");
  const steps = h("ol", {class: "ixl-steps"});
  const out = h("div");
  const intro = h("div", {class: "ixl-intro"},
   h("h2", {}, "Liveness check"),
   h("p", {class: "lead"}, "Proves a real person is in front of the camera."),
   h("ol", {},
    h("li", {}, h("i", {}, "1"), h("div", {}, h("b", {}, "Fit your face in the oval"), h("span", {}, "Good light, face uncovered, no one else in view."))),
    h("li", {}, h("i", {}, "2"), h("div", {}, h("b", {}, "Follow the random instructions"), h("span", {}, "You may be asked to turn, tilt, or circle your head, blink, smile, or open your mouth."))),
    h("li", {}, h("i", {}, "3"), h("div", {}, h("b", {}, "Get your result"), h("span", {}, "Takes about fifteen seconds.")))),
   button);
  const stageWrap = h("div", {}, stage, h("div", {class: "actions"}));
  root.replaceChildren(h("div", {class: "ixl"},
   h("div", {}, intro, stageWrap),
   h("div", {}, h("h2", {}, "Challenges"), steps,
    h("p", {class: "ixl-note"}, "The server chooses the actions, checks every frame, and signs the result. The browser only sends camera frames, so the outcome cannot be changed on this device."),
    out)));
  stageWrap.hidden = true;

  let stream = null, abort = null, challenge = null, guiding = 0, lastGuide = null;
  const mappedOval = () => {
   const w = stage.clientWidth, hgt = stage.clientHeight;
   const vw = video.videoWidth || w, vh = video.videoHeight || hgt;
   const scale = Math.max(w / vw, hgt / vh), left = (w - vw * scale) / 2, top = (hgt - vh * scale) / 2;
   if (!lastGuide) {
    const height = Math.min(hgt * 0.72, w * 0.82 / 0.75), width = height * 0.75;
    return {w, hgt, cx: w / 2, cy: hgt * 0.08 + height / 2, rx: width / 2, ry: height / 2};
   }
   return {w, hgt, cx: left + lastGuide.centerX * vw * scale, cy: top + lastGuide.centerY * vh * scale,
    rx: lastGuide.radiusX * vw * scale, ry: lastGuide.radiusY * vh * scale};
  };
  const drawGuideFx = () => {
   const w = stage.clientWidth, hgt = stage.clientHeight; if (!w) return;
   fx.width = w; fx.height = hgt;
   const g = fx.getContext("2d"); g.clearRect(0, 0, w, hgt);
   if (!challenge) return;
   const {cx, cy, rx, ry} = mappedOval(), width = rx * 2, height = ry * 2;
   const t = (performance.now() / 1100) % 1, gap = 34;
   const chevrons = (x, y, angle) => { g.save(); g.translate(x, y); g.rotate(angle); g.lineWidth = 4; g.lineCap = "round"; g.lineJoin = "round";
    for (let i = 0; i < 3; i++) { const shift = ((t - i * 0.25) % 1 + 1) % 1, alpha = 0.25 + 0.75 * (1 - Math.abs(shift * 2 - 1)), px = (i - 1) * 16, s = 11;
     g.strokeStyle = `rgba(56,189,248,${alpha})`; g.beginPath(); g.moveTo(px - s / 2, -s); g.lineTo(px + s / 2, 0); g.lineTo(px - s / 2, s); g.stroke(); }
    g.restore(); };
   if (challenge === "turn-left") chevrons(cx - width / 2 - gap, cy, Math.PI);
   else if (challenge === "turn-right") chevrons(cx + width / 2 + gap, cy, 0);
   else if (challenge === "look-up") chevrons(cx, cy - height / 2 - gap * 0.9, -Math.PI / 2);
   else if (challenge === "look-down") chevrons(cx, cy + height / 2 + gap * 0.9, Math.PI / 2);
   else if (challenge === "circle-clockwise" || challenge === "circle-counterclockwise") {
    const sweep = challenge === "circle-clockwise" ? 1 : -1, rx = width / 2 + 18, ry = height / 2 + 18;
    for (let k = 0; k < 10; k++) { const a = 2 * Math.PI * (t - k * 0.025) * sweep - Math.PI / 2, r = 6 - k * 0.4;
     g.fillStyle = `rgba(56,189,248,${1 - k / 10})`; g.beginPath(); g.arc(cx + rx * Math.cos(a), cy + ry * Math.sin(a), r, 0, Math.PI * 2); g.fill(); }
   }
   guiding = requestAnimationFrame(drawGuideFx);
  };
  const stop = () => { stream?.getTracks().forEach(t => t.stop()); stream = null; video.srcObject = null; };
  window.addEventListener("pagehide", () => { abort?.abort(); stop(); });
  document.addEventListener("visibilitychange", () => { if (document.hidden) { abort?.abort(); stop(); } });

  let size = [3, 4];
  const ellipsePath = (cx, cy, rx, ry) => `M${cx} ${cy - ry}A${rx} ${ry} 0 1 1 ${cx} ${cy + ry}A${rx} ${ry} 0 1 1 ${cx} ${cy - ry}Z`;
  function drawGuide(guide) {
   if (guide) lastGuide = guide;
   const {w, hgt, cx, cy, rx, ry} = mappedOval();
   if (!w) return;
   const oval = ellipsePath(cx, cy, rx, ry);
   overlay.setAttribute("viewBox", `0 0 ${w} ${hgt}`);
   mask.setAttribute("d", `M0 0H${w}V${hgt}H0Z` + oval);
   track.setAttribute("d", oval); ring.setAttribute("d", oval);
  }
  function renderSteps(state) {
   const count = state.count || state.challenge?.count || 0;
   const failed = !!state.failure;
   const now = state.challenge?.index ?? (state.phase === "positioning" ? -1 : count);
   const at = failed ? (state.failedAt ?? -1) : null;
   const positioned = state.phase !== "positioning" && !(failed && at === -1 && !state.lastChallenge);
   const items = [h("li", {class: failed && !state.lastChallenge && state.completed === 0 && at === -1 ? "fail" : positioned ? "done" : "now"},
    h("span", {}, positioned ? "✓" : "1"), "Position your face")];
   top.replaceChildren();
   for (let i = 0; i < count; i++) {
    const done = i < (state.completed ?? 0), current = i === now && state.phase === "challenge", lost = failed && i === at;
    const label = done ? NAMES[state.doneIds[i]] || "Done" : current ? NAMES[state.challenge.id] : lost && state.lastChallenge ? NAMES[state.lastChallenge.id] : "Random action";
    const cls = done ? "done" : lost ? "fail" : current ? "now" : "";
    items.push(h("li", {class: cls}, h("span", {}, done ? "✓" : lost ? "✕" : String(i + 2)), label));
    top.append(h("i", {class: done ? "done" : current ? "now" : ""}));
   }
   const finalDone = state.phase === "checking";
   items.push(h("li", {class: state.phase === "final" ? "now" : finalDone ? "done" : failed && at === count ? "fail" : ""}, h("span", {}, finalDone ? "✓" : String(count + 2)), "Look straight"));
   steps.replaceChildren(...items);
  }

  function render(state) {
   if (state.guide) drawGuide(state.guide);
   const code = state.prompt?.code || "";
   prompt.hidden = false;
   prompt.className = "ixl-prompt" + (WARN.has(code) || state.outside ? " warn" : code === "hold_still" ? " ok" : "");
   prompt.replaceChildren(...(GLYPHS[code] ? [glyph(code)] : []), h("span", {}, state.prompt?.text || ""));
   const p = state.phase === "challenge" ? (state.challenge.index + state.actionProgress) / state.count : state.phase === "positioning" ? 0 : state.phase === "final" || state.phase === "checking" ? 1 : 0;
   ring.setAttribute("stroke-dasharray", `${(p * 100).toFixed(2)} 100`);
   ring.setAttribute("stroke", state.outside || WARN.has(code) ? "#f87171" : p >= 1 ? "#22d39a" : "#38bdf8");
   renderSteps(state);
  }

  button.onclick = async () => {
   if (abort) { abort.abort(); return; }
   abort = new AbortController();
   button.textContent = "Cancel";
   out.replaceChildren();
   const doneIds = [];
   try {
    if (!navigator.mediaDevices?.getUserMedia) throw Error("Camera access needs a supported browser over a secure connection.");
    if (!window.IdentixiaLiveness) throw Error("The liveness client could not load.");
    intro.hidden = true;
    stageWrap.hidden = false;
    stage.hidden = false;
    stageWrap.querySelector(".actions")?.append(button);
    stream = await navigator.mediaDevices.getUserMedia({video: {facingMode: "user", width: {ideal: 640}, height: {ideal: 480}}, audio: false});
    video.srcObject = stream;
    await video.play();
    size = [video.videoWidth, video.videoHeight];
    stage.style.aspectRatio = "3 / 4";
    idle.hidden = true;
    let last = null, lastChallenge = null, lastPhase = "positioning";
    const client = new window.IdentixiaLiveness({endpoint: "/execute", headers: window.ixHeaders ? window.ixHeaders() : {}});
    const result = await client.run({video, signal: abort.signal, onState: state => {
     if (last?.challenge && (state.completed ?? 0) > (last.completed ?? 0)) doneIds.push(last.challenge.id);
     if (state.challenge) lastChallenge = state.challenge;
     if (!state.failure) lastPhase = state.phase;
     last = state;
     const next = state.phase === "challenge" ? state.challenge?.id : null;
     if (next !== challenge) { challenge = next; cancelAnimationFrame(guiding); if (challenge) drawGuideFx(); else { const g = fx.getContext("2d"); g.clearRect(0, 0, fx.width, fx.height); } }
     const failedAt = lastPhase === "challenge" ? lastChallenge?.index : lastPhase === "final" ? state.count : -1;
     render({...state, doneIds, lastChallenge, failedAt});
    }});
    const live = result.status === "live";
    prompt.className = "ixl-prompt " + (live ? "ok" : "warn");
    prompt.replaceChildren(h("span", {}, live ? "Live person confirmed" : result.status === "spoof" ? "Presentation attack suspected" : "Check not completed"));
    ring.setAttribute("stroke-dasharray", "100 100"); ring.setAttribute("stroke", live ? "#22d39a" : "#f87171");
    const verifyOut = h("div");
    const verify = h("button", {class: "btn soft", onclick: async () => {
     try { const v = await client.verify(result.token); verifyOut.replaceChildren(verdict(v.valid ? "pass" : "fail", v.valid ? "Signature valid" : "Token rejected", v.valid ? `Signed ${new Date(v.claims.iat * 1000).toLocaleTimeString()} · expires ${new Date(v.claims.exp * 1000).toLocaleTimeString()}` : v.reason)); }
     catch (e) { verifyOut.replaceChildren(verdict("warn", "Could not verify", e.message)); }
    }}, "Verify result token");
    out.replaceChildren(
     verdict(live ? "pass" : result.status === "spoof" ? "fail" : "warn", live ? "Live person confirmed" : result.status === "spoof" ? "Presentation attack suspected" : "Check not completed",
      `${result.reason} · ${result.report.challenges.map(id => NAMES[id] || id).join(", ")} · ${(result.report.durationMs / 1000).toFixed(1)} s`, pct(result.score)),
     ...(Number.isFinite(result.score) ? [bar(result.score)] : []),
     h("p", {class: "ixl-note"}, "Result token: your backend verifies it with verifyLivenessResult before trusting the outcome."),
     h("div", {class: "ixl-token"}, result.token), verify, verifyOut,
     json({status: result.status, score: result.score, checks: result.checks, report: result.report}));
   } catch (error) {
    prompt.hidden = false;
    prompt.className = "ixl-prompt warn";
    prompt.replaceChildren(h("span", {}, error.code === "cancelled" ? "Check cancelled" : error.message));
    out.replaceChildren(verdict("warn", error.code === "cancelled" ? "Check cancelled" : "Check not completed", error.message));
   } finally {
    stop(); abort = null; challenge = null; cancelAnimationFrame(guiding); button.textContent = "Check again";
    intro.hidden = false; stageWrap.hidden = true; stage.hidden = true;
    intro.append(button);
   }
  };
 }
};
