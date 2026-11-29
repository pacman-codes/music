"""One-track bounded neural inference subprocess; optional offline runner."""
from __future__ import annotations

import argparse
import json
import os
import signal
import resource
import subprocess
import sys
import time
from pathlib import Path

from music_bot.native_embeddings import DIM, VERSION, Embeddings, normalized, verify_model
from music_bot.native_media import probe
from music_bot.native_embedding_resources import inspect_resources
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
    with subprocess.Popen([sys.executable,"-m","music_bot.native_embedding_worker",
                            "--extract",str(path),"--model",str(model)],
                          env=env,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,
                          start_new_session=True) as child:
        try:
            stdout,_=child.communicate(timeout=180)
        except subprocess.TimeoutExpired:
            try:os.killpg(child.pid,signal.SIGKILL)
            except ProcessLookupError:pass
            child.communicate()
            raise
        if child.returncode:
            raise subprocess.CalledProcessError(child.returncode,child.args)
    return normalized(json.loads(stdout))


def run(root,model,digest,*,once=False,batch=1,extractor=infer,guard=inspect_resources):
    import fcntl
    if type(batch) is not int or not 1<=batch<=10:
        raise ValueError("Batch must be 1–10")
    if once:batch=1
    report={"state":"ready","attempted":0,"completed":0,"failed":0}
    resources=guard()
    report["resources"]=resources
    if not resources["ready"]:
        return {**report,"state":"blocked"}
    model=Path(model).resolve()
    verify_model(model,digest)
    store=NativeStorage(Library(root/"music.db"),root/"audio")
    embeddings=Embeddings(store)
    with (root/"neural-worker.lock").open("a") as lock:
        try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError:return {**report,"state":"worker_busy"}
        for n in range(batch):
            resources=guard()
            report["resources"]=resources
            if not resources["ready"]:
                report["state"]="blocked"
                break
            job=embeddings.next_job(digest)
            if job is None:
                # Explicit invocation can reactivate an already analyzed model
                # without recomputing all of its embeddings.
                if embeddings.model()!=digest:
                    with embeddings.db.con() as con:
                        ready=con.execute("""SELECT 1 FROM native_embeddings e
                          JOIN native_audio a ON a.sha256=e.sha256
                          WHERE e.model_digest=? AND e.version=? AND e.vector IS NOT NULL LIMIT 1""",
                          (digest,VERSION)).fetchone()
                    if ready:embeddings.activate(digest)
                report["state"]="queue_empty"
                break
            sha,tid=job
            report["attempted"]+=1
            original=store.audio(tid)
            started=time.monotonic()
            try:
                if not original or original[0].name!=sha:raise ValueError("Asset unavailable")
                values=extractor(original[0],model)
                embeddings.put(sha,digest,list(values))
                # Do not advertise a new model until a valid vector is committed.
                if embeddings.model()!=digest:embeddings.activate(digest)
                report["completed"]+=1
                report["state"]="completed"
            except (ValueError,OSError,RuntimeError,subprocess.SubprocessError):
                report["failed"]+=1
                report["state"]="failed"
                # A failed inference may indicate resource exhaustion. Do not
                # spend the rest of the batch retrying or claiming more jobs.
                break
            finally:
                report["last_job_seconds"]=round(time.monotonic()-started,2)
                report["child_peak_rss_mib"]=round(resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss/1024,1)
            if n+1<batch:time.sleep(3)
    return report


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--model",type=Path,default=Path("/models/msd-musicnn-1.pb"))
    parser.add_argument("--sha256",default=os.environ.get("LAIN_MODEL_SHA256",""))
    parser.add_argument("--once",action="store_true")
    parser.add_argument("--batch",type=int,choices=range(1,11),default=1)
    parser.add_argument("--preflight",action="store_true")
    parser.add_argument("--extract",type=Path)
    args=parser.parse_args()
    if args.extract:
        print(json.dumps(extract(args.extract,args.model),allow_nan=False))
    elif args.preflight:
        report=inspect_resources()
        try:
            verify_model(args.model,args.sha256)
            report["model_verified"]=True
        except (ValueError,OSError):
            report["model_verified"]=False
        print(json.dumps(report,sort_keys=True))
        if not report["ready"] or not report["model_verified"]:raise SystemExit(2)
    else:
        root=Path(os.environ.get("LAIN_DATA_DIR","data/standalone"))
        report=run(root,args.model,args.sha256,once=args.once,batch=args.batch)
        print(json.dumps(report,sort_keys=True))
        if report["state"] in ("blocked","worker_busy","failed"):raise SystemExit(2)


if __name__=="__main__":
    main()
