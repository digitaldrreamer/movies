#!/usr/bin/env python3
"""Exercise rqbit with a synthetic local seed. No trackers, DHT, or public peers."""
import base64
import hashlib
import json
import os
import pathlib
import socket
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

root = pathlib.Path(__file__).resolve().parents[1]
engine = root / "Sources/Nocturne/Resources/rqbit"
clip = root / "build/QA/playback-check.mp4"
directory = root / "build/QA" / ("torrent-" + uuid.uuid4().hex[:8])
directory.mkdir(parents=True)
children = []
credential = "nocturne:" + uuid.uuid4().hex
authorization = "Basic " + base64.b64encode(credential.encode()).decode()

def port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]

def request(api, path="", data=None, query=None, headers=None, authenticated=True):
    url = f"http://127.0.0.1:{api}/{path}"
    if query:
        url += "?" + urllib.parse.urlencode(query)
    h = {"Authorization": authorization} if authenticated else {}
    h.update(headers or {})
    return urllib.request.urlopen(urllib.request.Request(url, data=data, headers=h), timeout=30)

def start(name, peer_port, create=False):
    api = port()
    output = directory / name
    args = [str(engine), "--http-api-listen-addr", f"127.0.0.1:{api}",
            "--disable-dht", "--disable-dht-persistence", "--disable-trackers",
            "--disable-lsd", "--disable-upnp-port-forward",
            "--listen-ip", "127.0.0.1", "--listen-port", str(peer_port),
            "--ratelimit-upload", "100000000", "--umask", "077"]
    if create:
        args += ["--http-api-allow-create"]
    args += ["server", "start", "--disable-persistence", str(output)]
    env = dict(os.environ, RQBIT_HTTP_BASIC_AUTH_USERPASS=credential)
    log = open(directory / (name + ".log"), "wb")
    process = subprocess.Popen(args, env=env, stdout=log, stderr=log)
    children.append((process, log))
    for _ in range(60):
        if process.poll() is not None:
            raise RuntimeError(f"{name} exited; inspect its QA log")
        try:
            with request(api):
                return api
        except Exception:
            time.sleep(0.1)
    raise RuntimeError(f"{name} did not become ready")

try:
    seed_peer = port()
    seed = start("seed", seed_peer, create=True)
    try:
        request(seed, authenticated=False)
        raise AssertionError("Unauthenticated API access was accepted")
    except urllib.error.HTTPError as error:
        assert error.code == 401, error.code
    with request(seed, "torrents/create", data=str(clip).encode(), query={"output": "torrent"}) as response:
        torrent = response.read()
    torrent_file = directory / "synthetic.torrent"
    torrent_file.write_bytes(torrent)
    client = start("client", port())
    peers = f"127.0.0.1:{seed_peer}"
    with request(client, "torrents", data=torrent, query={"list_only": "true", "initial_peers": peers}) as response:
        listed = json.load(response)
    assert listed["details"]["files"][0]["name"].endswith(".mp4")
    with request(client, "torrents", data=torrent, query={"only_files": "0", "initial_peers": peers, "sub_folder": "selected", "overwrite": "true"}) as response:
        added = json.load(response)
    identifier = added["id"]
    with request(client, f"torrents/{identifier}/stream/0", headers={"Range": "bytes=0-1048575"}) as response:
        chunk = response.read()
        assert response.status == 206
    assert chunk == clip.read_bytes()[:1048576]
    native = directory.parent / "check-native-player"
    if native.exists():
        env = dict(os.environ, NOCTURNE_TEST_HTTP_AUTH=authorization)
        subprocess.run([str(native), str(root / "build/Nocturne.app/Contents/Frameworks/libmpv.2.dylib"),
                        f"http://127.0.0.1:{client}/torrents/{identifier}/stream/0",
                        str(directory / "native-http-frame.ppm")], env=env, check=True, timeout=20)
    with request(client, f"torrents/{identifier}/metadata") as response:
        assert response.read() == torrent
    stats = {}
    for _ in range(100):
        with request(client, f"torrents/{identifier}/stats/v1") as response:
            stats = json.load(response)
        if stats.get("finished"):
            break
        time.sleep(0.1)
    file = pathlib.Path(added["output_folder"]) / added["details"]["files"][0]["name"]
    assert stats.get("finished"), stats
    assert hashlib.sha256(file.read_bytes()).digest() == hashlib.sha256(clip.read_bytes()).digest()
    result = {"authentication": "401 without credentials", "metadataOnlySelection": True,
              "rangeStreaming": "206; exact 1 MiB", "completedFile": str(file),
              "downloadedBytes": stats.get("progress_bytes"), "completeFileHashMatches": True,
              "publicNetworkUsed": False, "stats": stats}
    (directory / "result.json").write_text(json.dumps(result, indent=2))
    print(json.dumps({k:v for k,v in result.items() if k != "stats"}, indent=2))
finally:
    for process, log in reversed(children):
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        log.close()
