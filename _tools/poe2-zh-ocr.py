"""Local line protocol: base64 PNG in, ASCII-escaped JSON out."""
import base64
import json
import sys
from pathlib import Path

from rapidocr_onnxruntime import RapidOCR


def configure_recognition(engine):
    # Keep RapidOCR's detector and batching. Older versions ignore rec_keys_path.
    folder = Path(__file__).resolve().parent / "ocr-v5"
    model = folder / "inference.onnx"
    alphabet = folder / "characters.txt"
    if not model.is_file() or not alphabet.is_file():
        return engine
    try:
        rec = engine.text_recognizer
        decoder = type(rec.postprocess_op)(str(alphabet))
        session = type(rec.session)(dict(model_path=str(model), use_cuda=False))
        if session.session.get_outputs()[0].shape[-1] != len(decoder.character):
            raise ValueError("OCR vocabulary size mismatch")
        rec.session, rec.postprocess_op = session, decoder
    except Exception as exc:
        print(f"Using bundled RapidOCR recognizer: {exc}", file=sys.stderr)
    return engine


def create_engine():
    # Older RapidOCR builds do not expose ORT options on the constructor.
    # Limit thread contention with the game only in this local worker.
    try:
        from rapidocr_onnxruntime import utils
        factory = utils.SessionOptions
    except (ImportError, AttributeError):
        return configure_recognition(RapidOCR())

    def options():
        opts = factory()
        opts.intra_op_num_threads = 4
        opts.add_session_config_entry("session.intra_op.allow_spinning", "0")
        return opts

    try:
        utils.SessionOptions = options
        return configure_recognition(RapidOCR())
    finally:
        utils.SessionOptions = factory


def read_frame(engine, request):
    # First-pass tooltips already contain large glyphs. Avoid enlarging the
    # detector input to 736px on the short side. Keep recognition at source size.
    fast = request.startswith(b"T:")
    frame = base64.b64decode(request[2:] if fast else request)
    ops = getattr(engine.text_detector, "preprocess_op", None)
    resize = ops[0] if isinstance(ops, (list, tuple)) and ops else None
    limit = getattr(resize, "limit_side_len", None)
    if not fast or not limit or getattr(resize, "limit_type", None) != "min":
        return engine(frame, use_cls=False)
    try:
        resize.limit_side_len = min(limit, 480)
        return engine(frame, use_cls=False)
    finally:
        resize.limit_side_len = limit


def main():
    engine = create_engine()
    last, reply = None, None
    for request in sys.stdin.buffer:
        try:
            if request != last:
                result, _ = read_frame(engine, request)
                lines = []
                for box, text, score in result or []:
                    xs, ys = zip(*box)
                    lines.append(dict(Text=text, X=int(min(xs)), Y=int(min(ys)),
                                      W=int(max(xs)-min(xs)), H=int(max(ys)-min(ys)),
                                      Score=float(score)))
                reply = json.dumps(dict(lines=lines))
                last = request
            print(reply, flush=True)
        except Exception as exc:
            print(json.dumps(dict(error=str(exc))), flush=True)


if __name__ == "__main__":
    main()
