import Foundation
import NebulaCore

/// JavaScript and CSS added to every web page. They restyle the page; they never read video frames,
/// and protected (encrypted) videos are left untouched.
enum WebScript {
    struct State: Encodable {
        var external: Bool
        var fill: Bool
        var filter: String
        var svg: [SVGPrimitive]
    }

    static let base = #"""
    (() => {
      if (window.__nx) return;
      const nx = window.__nx = { state: window.__nxInitial || { external: false, fill: false, filter: "", svg: [] } };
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

      // Pages hide their full-screen button when the browser says it has none,
      // which an external screen would otherwise report.
      const supported = (proto, name) => {
        const original = Object.getOwnPropertyDescriptor(proto, name);
        try {
          Object.defineProperty(proto, name, { configurable: true, get() {
            if (nx.state.external) return true;
            return original && original.get ? original.get.call(this) : false;
          } });
        } catch (e) {}
      };
      supported(Document.prototype, "fullscreenEnabled");
      supported(Document.prototype, "webkitFullscreenEnabled");
      supported(HTMLVideoElement.prototype, "webkitSupportsFullscreen");

      const markProtected = (e) => { if (e.target && e.target.setAttribute) e.target.setAttribute("data-nx-drm", ""); };
      document.addEventListener("encrypted", markProtected, true);
      document.addEventListener("webkitneedkey", markProtected, true);

      nx.video = () => [...document.querySelectorAll("video")]
        .sort((a, b) => b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight)[0];

      // A constructed sheet is used where possible, since some sites block <style> tags.
      const sheet = (() => { try { return new CSSStyleSheet(); } catch (e) { return null; } })();
      const style = document.createElement("style");
      const svgNS = "http://www.w3.org/2000/svg";
      let svgHolder = null;
      const build = (item) => {
        const node = document.createElementNS(svgNS, item.tag);
        for (const [k, v] of Object.entries(item.attrs)) node.setAttribute(k, v);
        for (const child of item.children) node.appendChild(build(child));
        return node;
      };
      const filterSVG = () => {
        if (svgHolder) { svgHolder.remove(); svgHolder = null; }
        if (!nx.state.svg || !nx.state.svg.length) return;
        svgHolder = document.createElementNS(svgNS, "svg");
        svgHolder.setAttribute("width", "0");
        svgHolder.setAttribute("height", "0");
        svgHolder.setAttribute("style", "position:absolute;width:0;height:0");
        const filter = build({ tag: "filter", attrs: { id: "nx-look", "color-interpolation-filters": "sRGB",
          x: "0", y: "0", width: "1", height: "1" }, children: nx.state.svg });
        svgHolder.appendChild(filter);
        (document.body || document.documentElement).appendChild(svgHolder);
      };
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
        if (sheet && document.adoptedStyleSheets) {
          sheet.replaceSync(text);
          if (!document.adoptedStyleSheets.includes(sheet)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
        } else {
          style.textContent = text;
          if (!style.isConnected) (document.head || document.documentElement).appendChild(style);
        }
        filterSVG();
        // Inline too, in case a site's rules win over ours.
        document.querySelectorAll("video").forEach((v) => {
          if (nx.state.filter && !v.hasAttribute("data-nx-drm")) v.style.setProperty("filter", nx.state.filter, "important");
          else v.style.removeProperty("filter");
        });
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
        if (!document.documentElement || !document.body) return;
        css();
        if (state.fill) { document.documentElement.setAttribute("data-nx-fill", ""); fill(); }
        else { document.documentElement.removeAttribute("data-nx-fill"); unmark(); }
      };

      setInterval(() => {
        document.querySelectorAll("video").forEach((v) => {
          if ((v.mediaKeys || v.webkitKeys) && !v.hasAttribute("data-nx-drm")) {
            v.setAttribute("data-nx-drm", "");
            v.style.removeProperty("filter");
          } else if (nx.state.filter && !v.hasAttribute("data-nx-drm") && v.style.getPropertyValue("filter") !== nx.state.filter) {
            v.style.setProperty("filter", nx.state.filter, "important");
          }
        });
        if (nx.state.svg && nx.state.svg.length && svgHolder && !svgHolder.isConnected) filterSVG();
        // Sites replace their player; keep the biggest video filling the screen.
        if (nx.state.fill) {
          const tagged = document.querySelector('video[data-nx="video"]');
          if (!tagged || !tagged.isConnected || tagged !== nx.video()) fill();
        }
      }, 1000);
    })();
    """#

    /// Runs before the page's own scripts, so they see the right full-screen support.
    static func initial(_ state: State) -> String {
        let json = (try? JSONEncoder().encode(state)).flatMap { String(data: $0, encoding: .utf8) } ?? "null"
        return "window.__nxInitial = \(json);"
    }

    static func apply(_ state: State) -> String {
        let json = (try? JSONEncoder().encode(state)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return "window.__nx && window.__nx.set(\(json));"
    }
}
