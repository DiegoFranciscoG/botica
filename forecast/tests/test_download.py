import gzip
import http.server
import threading

import pytest

from botica import catalog, cli, download


@pytest.fixture
def server():
    """Un servidor local que contesta lo que cada prueba le deje preparado, en orden."""
    answers: list[tuple[int, bytes, int | None]] = []

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            status, body, length = answers.pop(0)
            self.send_response(status)
            self.send_header("Content-Length", str(len(body) if length is None else length))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass

    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    yield answers, f"http://127.0.0.1:{httpd.server_port}/{{year}}"
    httpd.shutdown()


GOOD = gzip.compress(b"{}\n")


def test_tries_again_and_keeps_only_whole_files(server, tmp_path):
    answers, url = server
    answers += [
        (503, b"", None),
        (200, GOOD[:-4], len(GOOD)),
        (200, b"<html>", None),
        (200, GOOD, None),
    ]
    waits: list[float] = []
    path = download.fetch(2026, tmp_path, url, wait=waits.append)
    assert path.read_bytes() == GOOD
    assert waits == [10, 20, 40]
    assert [p.name for p in tmp_path.iterdir()] == ["2026.jsonl.gz"]
    assert len(download.fingerprint(path)) == 64


def test_a_year_the_source_does_not_have_yet(server, tmp_path):
    answers, url = server
    answers += [(404, b"", None)]
    assert download.fetch(2027, tmp_path, url, wait=lambda _: pytest.fail("no hay que insistir")) is None


def test_gives_up_without_leaving_halves(server, tmp_path):
    answers, url = server
    answers += [(500, b"", None)] * 2
    with pytest.raises(SystemExit, match="No se pudo descargar 2026"):
        download.fetch(2026, tmp_path, url, tries=2, wait=lambda _: None)
    assert list(tmp_path.iterdir()) == []


def test_download_order(monkeypatch, tmp_path, capsys):
    def fake(year, folder):
        if year == 2027:
            return None
        path = folder / f"{year}.jsonl.gz"
        path.write_bytes(GOOD)
        return path

    monkeypatch.setattr(download, "fetch", fake)
    cli.main(["download", "--years", "2024..2027", "--folder", str(tmp_path)])
    assert [line.split()[0] for line in capsys.readouterr().out.splitlines()] == [
        "2024.jsonl.gz",
        "2025.jsonl.gz",
        "2026.jsonl.gz",
        "2027:",
    ]


def test_catalog_order(tmp_path, medicines, capsys):
    head = "codigo;producto\n"
    rows = (
        "352604597;Losartán, Sólido oral, 50 mg, Caja x blíster/ristra\n"
        "352604598;Losartán, Sólido oral, 50 mg, Frasco\n"
        "111;Papel bond\n"
    )
    source, target = tmp_path / "vae.csv", tmp_path / "medicines.csv"
    source.write_bytes((head + rows).encode("latin-1"))
    cli.main(["catalog", str(source), "--target", str(target)])
    assert "1 medicinas" in capsys.readouterr().out
    assert "352604597|352604598" in target.read_text(encoding="utf-8")
    assert catalog.MEDICINE_PREFIX == "35260"
