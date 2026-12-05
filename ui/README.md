# Chat UI

A single-page chat client for the Radiance server (`radiance/run.sh`) that shows, under each
reply, time to first token, prefill speed (`prompt_tokens ÷ TTFT`), decode speed, token
counts and cached prompt tokens, plus session averages in the header.

```bash
ui/start.sh        # background, http://127.0.0.1:5173; prints a first-visit link with the key
ui/stop.sh
python3 ui/serve.py [port]   # or in the foreground
```

- Radiance requires a bearer key (`~/.config/radiance/api-key`): paste it after the **key**
  button in the header (or open the page once with
  `&key=<key>`); the browser keeps it in localStorage for that endpoint and the page removes
  it from the address bar. Later visits need only `http://127.0.0.1:5173/`.
- The default server is Radiance on `http://127.0.0.1:8000`; any other OpenAI-compatible server
  works with `?api=http://host:port`.
- Serve it over http; `file://` sends `Origin: null`, which servers refuse.
- Thinking is off by default (toggle in the header). State lives in the page only.
- For engine-side numbers (VRAM, draft acceptance, queue, link counters) open Radiance's own
  dashboard at `http://127.0.0.1:8000/`.
