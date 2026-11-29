from music_bot.native_embedding_resources import inspect_resources,MIB


def fixture(tmp_path,host=1600,limit=1024,used=100):
    proc=tmp_path/"proc"
    cg=tmp_path/"cg"
    proc.mkdir()
    cg.mkdir()
    (proc/"meminfo").write_text(f"MemAvailable: {host*1024} kB\n")
    (cg/"memory.max").write_text(str(limit*MIB))
    (cg/"memory.current").write_text(str(used*MIB))
    return proc,cg


def test_admission_checks_host_and_container(tmp_path):
    proc,cg=fixture(tmp_path)
    assert inspect_resources(proc,cg)["ready"]
    (proc/"meminfo").write_text("MemAvailable: 100000 kB\n")
    assert inspect_resources(proc,cg)["reason"]=="host_memory_low"
    (proc/"meminfo").write_text("MemAvailable: 2000000 kB\n")
    (cg/"memory.current").write_text(str(400*MIB))
    assert inspect_resources(proc,cg)["reason"]=="container_memory_low"
    (cg/"memory.max").write_text(str(2048*MIB))
    assert inspect_resources(proc,cg)["reason"]=="container_limit_too_high"
    (cg/"memory.max").write_text("max")
    assert inspect_resources(proc,cg)["reason"]=="container_memory_unknown"


def test_v1_and_missing_host(tmp_path):
    proc,cg=fixture(tmp_path)
    (cg/"memory.max").unlink()
    (cg/"memory.current").unlink()
    (cg/"memory").mkdir()
    (cg/"memory/memory.limit_in_bytes").write_text(str(1024*MIB))
    (cg/"memory/memory.usage_in_bytes").write_text(str(128*MIB))
    assert inspect_resources(proc,cg)["ready"]
    (proc/"meminfo").unlink()
    assert inspect_resources(proc,cg)["reason"]=="host_memory_unknown"
