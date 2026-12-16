import Foundation
import NebulaCore

/// JavaScript and CSS added to every web page. They restyle the page; they never read video frames,
/// and protected (encrypted) videos are left untouched.
enum WebScript {
    struct State: Encodable {
        var external: Bool
        var fill: Bool
        var filter: String
    }

    static let base = #"""
    (() => {
      if (window.__nx) return;
      const nx = window.__nx = { state: { external: false, fill: false, filter: "" } };
      const post = (m) => { try { webkit.messageHandlers.nebula.postMessage(m); } catch (e) {} };

      // On the glasses a page's own full screen would open on the iPhone instead,
      // so it becomes our full-screen video mode there.
      const wrap = (proto, name, message) => {
        const original = proto && proto[name];
        if (!original) return;
        proto[name] = function () {
          if (nx.state.external) { post(message); return Promise.resolve(); }
          return original.apply(this, arguments);
        };
      };
      wrap(Element.prototype, "requestFullscreen", "fill");
      wrap(Element.prototype, "webkitRequestFullscreen", "fill");
      wrap(Element.prototype, "webkitRequestFullScreen", "fill");
      wrap(HTMLVideoElement.prototype, "webkitEnterFullscreen", "fill");
      wrap(HTMLVideoElement.prototype, "webkitEnterFullScreen", "fill");
      wrap(Document.prototype, "exitFullscreen", "unfill");
      wrap(Document.prototype, "webkitExitFullscreen", "unfill");

      const markProtected = (e) => { if (e.target && e.target.setAttribute) e.target.setAttribute("data-nx-drm", ""); };
      document.addEventListener("encrypted", markProtected, true);
      document.addEventListener("webkitneedkey", markProtected, true);

      nx.video = () => [...document.querySelectorAll("video")]
        .sort((a, b) => b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight)[0];

      const style = document.createElement("style");
      const css = () => {
        let text = `
          html[data-nx-fill], html[data-nx-fill] body { background: #000 !important; overflow: hidden !important; }
          html[data-nx-fill] body * { visibility: hidden !important; }
          html[data-nx-fill] [data-nx="chain"] { visibility: visible !important; transform: none !important;
            filter: none !important; contain: none !important; will-change: auto !important; perspective: none !important; }
          html[data-nx-fill] video[data-nx="video"] { visibility: visible !important; position: fixed !important;
            left: 0 !important; top: 0 !important; right: auto !important; bottom: auto !important;
            width: 100vw !important; height: 100vh !important; max-width: none !important; max-height: none !important;
            margin: 0 !important; z-index: 2147483647 !important; object-fit: contain !important; background: #000 !important; }`;
        if (nx.state.filter) text += `\nvideo:not([data-nx-drm]) { filter: ${nx.state.filter} !important; }`;
        style.textContent = text;
        if (!style.isConnected) (document.head || document.documentElement).appendChild(style);
      };

      const unmark = () => document.querySelectorAll("[data-nx]").forEach((e) => e.removeAttribute("data-nx"));
      const fill = () => {
        unmark();
        const v = nx.video();
        if (!v) return;
        v.setAttribute("data-nx", "video");
        for (let e = v.parentElement; e && e !== document.documentElement; e = e.parentElement) e.setAttribute("data-nx", "chain");
      };

      nx.set = (state) => {
        nx.state = state;
        if (!document.documentElement) return;
        css();
        if (state.fill) { document.documentElement.setAttribute("data-nx-fill", ""); fill(); }
        else { document.documentElement.removeAttribute("data-nx-fill"); unmark(); }
      };

      setInterval(() => {
        document.querySelectorAll("video").forEach((v) => {
          if ((v.mediaKeys || v.webkitKeys) && !v.hasAttribute("data-nx-drm")) v.setAttribute("data-nx-drm", "");
        });
        // Sites replace their player; keep the biggest video filling the screen.
        if (nx.state.fill) {
          const tagged = document.querySelector('video[data-nx="video"]');
          if (!tagged || !tagged.isConnected || tagged !== nx.video()) fill();
        }
      }, 1000);
    })();
    """#

    static func apply(_ state: State) -> String {
        let json = (try? JSONEncoder().encode(state)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return "window.__nx && window.__nx.set(\(json));"
    }
}
