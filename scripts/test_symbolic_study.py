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
print(f"standalone symbolic mathematical CLI: {checks} acceptance cases passed")
