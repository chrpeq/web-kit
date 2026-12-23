"""Static server for render-check.sh that can append a measuring script.

`python3 probe_server.py PORT DIR` serves DIR on 127.0.0.1:PORT. A request for
an .html file with `?probe=1` gets the file exactly as stored on disk plus one
<script> before </body> that measures the live page and writes the result as
JSON into <pre id="__probe">. The skeleton and its stylesheets are untouched and
it stays the top-level page, so colour-scheme preference and viewport width
apply exactly as they would for a visitor. `/_frame.html?p=PAGE&w=WIDTH` embeds
a probed page in an iframe of WIDTH px, for widths a headless window cannot reach.
"""
import html
import http.server
import sys
from functools import partial
from urllib.parse import urlsplit, parse_qs

PROBE = b"""<script>
(() => {
  const cv = document.createElement('canvas'); cv.width = cv.height = 1;
  const cx = cv.getContext('2d', {willReadFrequently: true});
  const px = c => { cx.clearRect(0,0,1,1); cx.fillStyle = c; cx.fillRect(0,0,1,1); return [...cx.getImageData(0,0,1,1).data]; };
  const root = document.documentElement, body = document.body;
  const links = [...document.querySelectorAll('link[rel=stylesheet]')];
  const bg = () => px(getComputedStyle(body).backgroundColor);
  const page = document.querySelector('.page');
  const r = {
    width: innerWidth,
    prefersDark: matchMedia('(prefers-color-scheme: dark)').matches,
    theme: links.map(l => l.getAttribute('href')).find(h => h.startsWith('theme-')) || null,
    sheets: links.map(l => [l.getAttribute('href'), !!(l.sheet && l.sheet.cssRules.length)]),
    dataTheme: root.getAttribute('data-theme'),
    colorScheme: getComputedStyle(root).colorScheme,
    pageDisplay: page ? getComputedStyle(page).display : null,
    bg: bg(), text: px(getComputedStyle(body).color),
    hScroll: root.scrollWidth > root.clientWidth,
  };
  root.removeAttribute('data-theme'); r.bgNoAttr = bg();
  root.setAttribute('data-theme', 'light'); r.bgLight = bg();
  root.setAttribute('data-theme', r.dataTheme);
  r.framed = window !== window.top;
  if (r.framed) { window.parent.postMessage(JSON.stringify(r), '*'); return; }
  const out = document.createElement('pre'); out.id = '__probe';
  out.textContent = JSON.stringify(r); body.appendChild(out);
})();
</script>
"""


# Headless Chromium will not open a window narrower than 500 px, so the 320 px
# reflow check loads the probed page in a 320 px iframe. Inside an iframe
# Chromium reports prefers-color-scheme from the embedding context, not the
# browser setting, so framed records are used for width checks only.
FRAME = """<!doctype html><html><body style="margin:0">
<iframe style="width:{w}px;height:800px;border:0" src="{page}?probe=1"></iframe>
<pre id="__probe"></pre>
<script>addEventListener('message', e => {{ document.getElementById('__probe').textContent = e.data; }});</script>
</body></html>
"""


class Handler(http.server.SimpleHTTPRequestHandler):
    def _send_html(self, body: bytes) -> None:
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:
        parts = urlsplit(self.path)
        query = parse_qs(parts.query)
        if parts.path == '/_frame.html':
            page = query.get('p', [''])[0]
            width = query.get('w', ['320'])[0]
            if not page.endswith('.html') or '/' in page or not width.isdigit():
                self.send_error(400)
                return
            # The page name lands inside an HTML attribute, so it is escaped.
            self._send_html(FRAME.format(w=width, page=html.escape(page, quote=True)).encode())
            return
        if parts.path.endswith('.html') and query.get('probe') == ['1']:
            path = self.translate_path(parts.path)
            try:
                body = open(path, 'rb').read()
            except OSError:
                self.send_error(404)
                return
            if b'</body>' not in body:
                self.send_error(500, 'page has no </body>')
                return
            self._send_html(body.replace(b'</body>', PROBE + b'</body>', 1))
            return
        super().do_GET()

    def log_message(self, *args: object) -> None:
        pass


if __name__ == '__main__':
    port, directory = int(sys.argv[1]), sys.argv[2]
    server = http.server.ThreadingHTTPServer(('127.0.0.1', port), partial(Handler, directory=directory))
    server.serve_forever()
