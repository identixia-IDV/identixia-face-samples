/*
 * Identixia server-verified active liveness: browser client.
 *
 *   const liveness = new IdentixiaLiveness({endpoint: "/execute", headers: {Authorization: "Bearer …"}});
 *   const result = await liveness.run({video, onState: state => render(state), signal: abort.signal});
 *   // result.status is "live", "spoof", or "failed"; send result.token to your backend and check it there
 *   // with verifyLivenessResult (options.consume: true), never trust the status the browser reports.
 *
 * The client only captures frames and shows what the server asks for. The server draws the challenges,
 * measures every frame, and signs the verdict.
 */
(function (global) {
  "use strict";

  class IdentixiaLivenessError extends Error {
    constructor(message, code, retryable) {
      super(message);
      this.name = "IdentixiaLivenessError";
      this.code = code || "error";
      this.retryable = !!retryable;
    }
  }

  class IdentixiaLiveness {
    constructor({endpoint = "/execute", headers = {}, fetch: fetcher} = {}) {
      this.endpoint = endpoint;
      this.headers = headers;
      this.fetch = fetcher || global.fetch.bind(global);
      this.canvas = document.createElement("canvas");
    }

    async call(operation, input = {}, options = {}, signal) {
      const response = await this.fetch(this.endpoint, {
        method: "POST", signal, credentials: "same-origin",
        headers: {"Content-Type": "application/json", ...this.headers},
        body: JSON.stringify({schema: "ix.face/1", operation, input, options}),
      });
      let body;
      try { body = await response.json(); } catch { throw new IdentixiaLivenessError("The server returned an unreadable response.", "transport", true); }
      if (typeof body.error === "string") throw new IdentixiaLivenessError(body.error, response.status === 401 ? "unauthorized" : "request");
      if (body.error) throw new IdentixiaLivenessError(body.error.message || body.error.code, body.error.code, body.error.retryable);
      return body.result;
    }

    /** One unmirrored JPEG of the current video frame, at most `width` pixels wide. */
    capture(video, width, quality) {
      const scale = Math.min(1, width / video.videoWidth);
      const w = Math.round(video.videoWidth * scale), h = Math.round(video.videoHeight * scale);
      if (this.canvas.width !== w || this.canvas.height !== h) { this.canvas.width = w; this.canvas.height = h; }
      this.canvas.getContext("2d").drawImage(video, 0, 0, w, h);
      return this.canvas.toDataURL("image/jpeg", quality).split(",")[1];
    }

    /**
     * Runs one session on a playing <video> and resolves with the signed result of finishLivenessChallenge.
     * `onState` receives every server state: prompt, challenge, progress, oval guide, and face box.
     */
    async run({video, onState = () => {}, signal, frameWidth = 640, quality = 0.85, returnSelfie = false} = {}) {
      if (!video || !video.videoWidth) throw new IdentixiaLivenessError("The camera is not ready.", "camera");
      const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
      let state = await this.call("startLivenessChallenge", {}, {}, signal);
      onState(state);
      const interval = Math.max(state.frame?.minIntervalMs || 0, 90);
      const sessionId = state.sessionId;
      try {
        let lastTime = -1;
        while (!state.readyToFinish) {
          if (signal?.aborted) throw new IdentixiaLivenessError("The check was cancelled.", "cancelled");
          // Send each camera frame once: wait for the video to advance.
          for (let i = 0; i < 20 && video.currentTime === lastTime; i++) await sleep(25);
          lastTime = video.currentTime;
          const started = performance.now();
          const frame = this.capture(video, frameWidth, quality);
          try {
            state = await this.call("submitLivenessFrame", {sessionId, frameToken: state.frameToken, frame: {base64: frame}}, {}, signal);
          } catch (error) {
            if (error.retryable) { await sleep(interval); continue; }
            if (error.code === "session_closed") break;
            throw error;
          }
          onState(state);
          const wait = interval - (performance.now() - started);
          if (wait > 0) await sleep(wait);
        }
      } catch (error) {
        if (error.name === "AbortError" || error.code === "cancelled") {
          await this.call("finishLivenessChallenge", {sessionId}, {cancel: true, reason: "Cancelled by the user."}).catch(() => {});
          throw new IdentixiaLivenessError("The check was cancelled.", "cancelled");
        }
        await this.call("finishLivenessChallenge", {sessionId}, {cancel: true, reason: error.message}).catch(() => {});
        throw error;
      }
      if (!state.failure) onState({...state, phase: "checking", prompt: {code: "checking", text: "Verifying…"}});
      return this.call("finishLivenessChallenge", {sessionId}, {returnSelfie}, signal);
    }

    /** Checks a result token. Call this from your backend, with consume: true, before you act on a result. */
    verify(token, {consume = false} = {}) {
      return this.call("verifyLivenessResult", {token}, {consume});
    }
  }

  global.IdentixiaLiveness = IdentixiaLiveness;
  global.IdentixiaLivenessError = IdentixiaLivenessError;
})(window);
