"""Installed standalone mathematical CLI acceptance; no media or file input."""
import subprocess
import sys

root = sys.argv[1]
guile = sys.argv[2] if len(sys.argv) > 2 else "guile"
checks = 0

def invoke(*args, status=0):
    global checks
    checks += 1
    p = subprocess.run([guile,"--no-auto-compile","-L",root+"/src",
                        root+"/scripts/symbolic-study.scm",*args],
                       text=True,capture_output=True,timeout=10)
    assert p.returncode == status, (args,p.returncode,p.stdout,p.stderr)
    return p.stdout.splitlines()

runs = ["a,0,3","b,10,12","a,1,3"]
windows = ["4,7","0,1","1,4"]
result = invoke("compose",*runs,"--",*windows)
assert result[0] == "status valid"
claimed = [s[4:] for s in result if s.startswith("run ")]
rows = [s[4:] for s in result if s.startswith("row ")]
assert claimed == ["b,11,12","a,1,3","a,0,3","b,10,11"], claimed
assert invoke("verify",*runs,"--",*windows,"--",*claimed,"--",*rows) == ["status valid"]
assert invoke("compose",*runs,"--",*windows) == result
assert invoke("verify",*runs,"--",*windows,"--",*claimed,"--",*rows[1:],status=2) == ["status invalid"]
assert invoke("verify",*runs,"--",*windows,"--",*claimed,"--",*reversed(rows),status=2) == ["status invalid"]
assert invoke("verify",*runs,"--",*windows,"--","a,0,1","--",*rows,status=2) == ["status invalid"]
assert invoke("inverse","a","1",*runs) == ["point 1","point 5"]
assert invoke("profile","a","0","4",*runs) == ["depth 0,1,1","depth 1,3,2","depth 3,4,0"]
assert invoke("flatten","7","4,7","0,3","--","1,4") == ["window 5,7","window 0,1"]
assert invoke("compose","--") == ["status valid"]
frac = invoke("compose","x,1/3,4/3","--","1/2,3/4")
assert "run x,5/6,13/12" in frac, frac
for args in [("compose","a,01,2","--","0,1"),
             ("compose","a,1/0,2","--","0,1"),
             ("compose","a,0,2","--","0,3"),
             ("compose","A,0,2","--","0,1"),
             ("verify","--","--","--","x"),
             ("profile","a","2","1",*runs)]:
    assert not invoke(*args,status=2)
# 1500 * 1500 independent linear-scan bound exceeds verifier budget.
large = [f"a,{2*i},{2*i+1}" for i in range(1500)]
assert invoke("compose",*large,"--","0,1500",status=3) == ["status unknown"]
# The work modes preserve ordinary output verbatim, then append actual
# traversal counters. These sparse runs each have length one; output
# coordinates are simply their indices plus the fractional displacement.
sparse = [f"x,{2*i},{2*i+1}" for i in range(256)]
slices = ["1/2,5/2","0,0","255,256","1/2,5/2"]
expected_runs = ["run x,1/2,1","run x,2,3","run x,4,9/2",
                 "run x,510,511","run x,1/2,1","run x,2,3","run x,4,9/2"]
normal = invoke("compose",*sparse,"--",*slices)
assert [s for s in normal if s.startswith("run ")] == expected_runs
work = invoke("compose-work",*sparse,"--",*slices)
assert work == normal + ["work searches 3 pieces 7"], work
assert invoke("compose-work","--","0,0") == ["status valid","work searches 0 pieces 0"]
assert invoke("compose-work",*large,"--","0,1500",status=3) == ["status unknown"]
assert not invoke("compose-work","x,01,2","--","0,1",status=2)
assert not invoke("compose-work","x,0,1","--","0,2",status=2)

def visits(args, expected, limit):
    result = invoke(*args)
    assert result[:-1] == expected, result
    fields = result[-1].split()
    assert fields[:2] == ["work","visits"] and len(fields) == 3, result
    count = int(fields[2])
    assert 0 <= count <= limit, result
    return count

assert 0 < visits(("inverse-work","x","401/2",*sparse), ["point 201/2"], 63)
assert 0 < visits(("profile-work","x","200","202",*sparse),
                  ["depth 200,201,1","depth 201,202,0"],63)
assert visits(("inverse-work","absent","0",*sparse), [], 0) == 0
assert visits(("profile-work","absent","1/2","3/2",*sparse),
              ["depth 1/2,3/2,0"],0) == 0
assert visits(("profile-work","x","1","1",*sparse), [],0) == 0
coincident = ["x,0,1"] * 128
assert visits(("inverse-work","x","1/2",*coincident),
              [f"point {2*i+1}/2" for i in range(128)],128) == 128
assert visits(("profile-work","x","0","2",*coincident),
              ["depth 0,1,128","depth 1,2,0"],128) == 128
assert not invoke("inverse-work","X","0",*sparse,status=2)
assert not invoke("profile-work","x","2","1",*sparse,status=2)
print(f"standalone symbolic mathematical CLI: {checks} acceptance cases passed")
