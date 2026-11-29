"""Jamendo artist-authorized MP3 downloads; no generic URL ingestion."""
from __future__ import annotations

import asyncio
import json
import os
import re
import tempfile
from contextlib import asynccontextmanager
from pathlib import Path
from urllib.parse import urljoin,urlsplit

import httpx

from music_bot.importer import MediaImportError, MAX_AUDIO_BYTES, _verify_file_signature

API="https://api.jamendo.com/v3.0/tracks/"
ID=re.compile(r"[1-9][0-9]{0,11}\Z")
HOST=re.compile(r"(?:prod-[0-9]{1,3}\.)?storage\.jamendo\.com\Z")
LICENSE=re.compile(r"https?://creativecommons\.org/licenses/(?:by|by-sa|by-nd|by-nc|by-nc-sa|by-nc-nd)/(?:1\.0|2\.0|2\.5|3\.0|4\.0)/?\Z")
TAGS=("electronic","drumandbass","jungle","dubstep","techno","ambient","hiphop","experimental","rock","jazz")


def client_id():
    value=os.environ.get("LAIN_JAMENDO_CLIENT_ID","").strip()
    return value if re.fullmatch(r"[a-zA-Z0-9_-]{1,128}",value) else ""


def storage_url(url,ident=None):
    if not isinstance(url,str) or not 1<=len(url)<=2048:raise MediaImportError("Invalid Jamendo source")
    try:
        p=urlsplit(url)
        valid=(p.scheme=="https" and HOST.fullmatch(p.hostname or "") and p.port in (None,443)
               and p.username is None and p.password is None and not p.fragment)
    except ValueError:valid=False
    if not valid:raise MediaImportError("Unapproved Jamendo storage host")
    if ident is not None and (p.path!=f"/download/track/{ident}/mp32/" or p.query):
        raise MediaImportError("Unexpected Jamendo track URL")
    return url


def parse_track(row):
    if not isinstance(row,dict):return None
    ident=str(row.get("id",""))
    if not ID.fullmatch(ident) or row.get("audiodownload_allowed") is not True:return None
    title,artist=row.get("name"),row.get("artist_name")
    license_url=row.get("license_ccurl")
    if not all(isinstance(v,str) and 1<=len(v.strip())<=250 for v in (title,artist)):return None
    if not isinstance(license_url,str) or not LICENSE.fullmatch(license_url):return None
    try:
        duration=int(row.get("duration",0))
        url=storage_url(row.get("audiodownload"),ident)
    except (ValueError,TypeError,MediaImportError):return None
    if not 1<=duration<=7200:return None
    return {"id":ident,"title":title.strip(),"artist":artist.strip(),"duration":duration,
            "license":license_url.replace("http://","https://",1),"url":url,
            "source":f"https://www.jamendo.com/track/{ident}"}


async def fetch(params,*,client=None):
    key=client_id()
    if not key:raise MediaImportError("Jamendo not configured")
    own=client is None
    client=client or httpx.AsyncClient(timeout=httpx.Timeout(15,connect=5),trust_env=False,follow_redirects=False)
    try:
        async with asyncio.timeout(25):
            async with client.stream("GET",API,params={"client_id":key,"format":"json","limit":20,
                    "audiodlformat":"mp32","type":"single albumtrack",**params},follow_redirects=False) as response:
                if response.status_code!=200:raise MediaImportError("Jamendo API unavailable")
                body=bytearray()
                async for block in response.aiter_bytes(16384):
                    body.extend(block)
                    if len(body)>512*1024:raise MediaImportError("Jamendo response too large")
            data=json.loads(body)
            if not isinstance(data,dict) or data.get("headers",{}).get("status")!="success":
                raise MediaImportError("Jamendo API error")
            rows=data.get("results")
            if not isinstance(rows,list):raise MediaImportError("Invalid Jamendo response")
            return [item for row in rows[:20] if (item:=parse_track(row)) is not None]
    except (httpx.HTTPError,TimeoutError,ValueError,AttributeError) as exc:
        raise MediaImportError("Jamendo API unavailable") from None
    finally:
        if own:await client.aclose()


async def search(q="",tag="",*,client=None):
    if tag and tag not in TAGS:raise ValueError("Invalid tag")
    return await fetch({**({"search":q} if q else {"order":"popularity_week"}),
                        **({"tags":tag} if tag else {})},client=client)


async def lookup(ident,*,client=None):
    if not ID.fullmatch(ident):raise ValueError("Invalid Jamendo ID")
    rows=await fetch({"id":ident,"limit":1},client=client)
    if len(rows)!=1 or rows[0]["id"]!=ident:raise MediaImportError("Download no longer authorized")
    return rows[0]


@asynccontextmanager
async def download(ident,*,client=None):
    """Recheck artist permission at transfer time, then bounded direct MP3."""
    own=client is None
    client=client or httpx.AsyncClient(timeout=httpx.Timeout(20,connect=5),trust_env=False,follow_redirects=False)
    try:
        row=await lookup(ident,client=client)
        url=row["url"]
        async with asyncio.timeout(90):
            with tempfile.TemporaryDirectory(prefix="lain-jamendo-") as tmp:
                path=Path(tmp)/"audio.mp3"
                for hop in range(4):
                    storage_url(url,ident if hop==0 else None)
                    async with client.stream("GET",url,follow_redirects=False,
                            headers={"Accept":"audio/mpeg,application/octet-stream","Accept-Encoding":"identity"}) as response:
                        if response.status_code in (301,302,303,307,308):
                            location=response.headers.get("location")
                            if not location or hop==3:raise MediaImportError("Unexpected Jamendo redirect")
                            url=storage_url(urljoin(url,location))
                            continue
                        if response.status_code!=200 or response.headers.get("content-type","").split(";")[0].strip().lower() not in ("audio/mpeg","audio/mp3","application/octet-stream"):
                            raise MediaImportError("Jamendo audio unavailable")
                        declared=response.headers.get("content-length")
                        if declared is not None and not 0<int(declared)<=MAX_AUDIO_BYTES:raise MediaImportError("Audio too large")
                        size=0
                        with path.open("wb") as out:
                            async for chunk in response.aiter_bytes(65536):
                                size+=len(chunk)
                                if size>MAX_AUDIO_BYTES:raise MediaImportError("Audio too large")
                                out.write(chunk)
                        if not size or declared is not None and size!=int(declared):raise MediaImportError("Incomplete audio")
                        _verify_file_signature(path,".mp3")
                        yield path,row
                        return
                raise MediaImportError("Jamendo audio unavailable")
    except (httpx.HTTPError,TimeoutError,ValueError) as exc:
        raise MediaImportError("Jamendo transfer failed") from None
    finally:
        if own:await client.aclose()
