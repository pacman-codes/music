"""One-track bounded neural inference subprocess; optional offline runner."""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

from music_bot.native_embeddings import DIM, Embeddings, normalized, verify_model
from music_bot.native_media import probe
from music_bot.native_storage import NativeStorage
from music_bot.storage import Library


def extract(path, model):
    # Imports are deliberately confined to the child process.
    import numpy as np
    from essentia.standard import TensorflowPredictMusiCNN
    info=probe(path)
    duration=info["duration_ms"]/1000
    seconds=min(30,duration)
    if seconds<3:raise ValueError("Audio too short for MusiCNN")
    raw=subprocess.run(["ffmpeg","-v","error","-nostdin","-protocol_whitelist","file,pipe",
        "-format_whitelist","mp3,mov,mp4,m4a,flac,ogg","-threads","1",
        "-ss",str(max(0,(duration-seconds)/2)),"-i",str(path),"-map","0:a:0",
        "-t",str(seconds),"-vn","-sn","-dn","-ac","1","-ar","16000","-f","f32le","pipe:1"],
        check=True,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=60).stdout
    audio=np.frombuffer(raw,dtype="<f4").copy()
    if not 48000<=audio.size<=480000 or not np.isfinite(audio).all():
        raise ValueError("Invalid sample")
    if float(np.sqrt(np.mean(audio*audio)))<0.0001:raise ValueError("Silent sample")
    predictor=TensorflowPredictMusiCNN(graphFilename=str(model),output="model/dense/BiasAdd")
    frames=np.asarray(predictor(audio),dtype=np.float64)
    if frames.ndim!=2 or frames.shape[1]!=DIM or not 1<=frames.shape[0]<=1000:
        raise ValueError("Unexpected MusiCNN output")
    return normalized(frames.mean(axis=0).tolist())


def infer(path,model):
    env={**os.environ,"CUDA_VISIBLE_DEVICES":"-1","OMP_NUM_THREADS":"1",
         "OPENBLAS_NUM_THREADS":"1","TF_NUM_INTRAOP_THREADS":"1","TF_NUM_INTEROP_THREADS":"1",
         "TF_CPP_MIN_LOG_LEVEL":"3"}
    result=subprocess.run([sys.executable,"-m","music_bot.native_embedding_worker",
                            "--extract",str(path),"--model",str(model)],
                          env=env,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,
                          check=True,timeout=180)
    return normalized(json.loads(result.stdout))


def run(root,model,digest,*,once=False,extractor=infer):
    import fcntl
    model=Path(model).resolve()
    verify_model(model,digest)
    store=NativeStorage(Library(root/"music.db"),root/"audio")
    embeddings=Embeddings(store)
    with (root/"neural-worker.lock").open("a") as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        # Activate only after validating the explicitly mounted model file.
        embeddings.activate(digest)
        while True:
            job=embeddings.next_job(digest)
            if job:
                sha,tid=job
                original=store.audio(tid)
                if original and original[0].name==sha:
                    try:
                        values=extractor(original[0],model)
                        embeddings.put(sha,digest,list(values))
                    except (ValueError,OSError,RuntimeError,subprocess.SubprocessError):
                        print("Neural analysis failed; bounded retry scheduled",flush=True)
            if once:return
            time.sleep(3 if job else 30)


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--model",type=Path,default=Path("/models/msd-musicnn-1.pb"))
    parser.add_argument("--sha256",default=os.environ.get("LAIN_MODEL_SHA256",""))
    parser.add_argument("--once",action="store_true")
    parser.add_argument("--extract",type=Path)
    args=parser.parse_args()
    if args.extract:
        print(json.dumps(extract(args.extract,args.model),allow_nan=False))
    else:
        root=Path(os.environ.get("LAIN_DATA_DIR","data/standalone"))
        run(root,args.model,args.sha256,once=args.once)


if __name__=="__main__":
    main()
