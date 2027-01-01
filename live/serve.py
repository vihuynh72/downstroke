# A page with the kinds of fields that the web has. Whoever asks /do has a line of JavaScript carried out in a tab, and gets its value.
import json, queue, threading, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

todo, done, lock = {}, {}, threading.Lock()
def of(tab):
    with lock: return todo.setdefault(tab, queue.Queue())

class Page(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass
    def say(self, text, kind='application/json'):
        data = text.encode()
        self.send_response(200); self.send_header('Content-Type', kind + '; charset=utf-8'); self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-store'); self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        url = urllib.parse.urlparse(self.path); tab = urllib.parse.parse_qs(url.query).get('tab', ['1'])[0]
        if url.path != '/next': return self.say((Path(__file__).parent / 'page.html').read_text(), 'text/html')
        try: self.say(json.dumps(of(tab).get(timeout=20)))
        except queue.Empty: self.say('null')
    def do_POST(self):
        url = urllib.parse.urlparse(self.path); body = self.rfile.read(int(self.headers.get('Content-Length', 0))).decode()
        tab = urllib.parse.parse_qs(url.query).get('tab', ['1'])[0]
        if url.path == '/done':
            answer = json.loads(body); waiting = done.get(answer['id'])
            if waiting: waiting.put(answer['value'])
            return self.say('null')
        number = str(id(body)) + str(threading.get_ident()); done[number] = queue.Queue(); of(tab).put({'id': number, 'js': body})
        try: self.say(json.dumps(done[number].get(timeout=8)))
        except queue.Empty: self.say(json.dumps('<no answer from the page>'))
        done.pop(number, None)

ThreadingHTTPServer(('127.0.0.1', 8123), Page).serve_forever()
