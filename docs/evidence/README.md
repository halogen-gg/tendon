# Evidence

`<phase>/linux.json` and `<phase>/windows.json` are written by `python tools/gate.py --phase <phase>
--record`, one on each system. Each records the compiler, the host and the result of every step, plus a hash of the
sources it tested. The full gate refuses evidence whose hash doesn't match the current sources.

`H0/bootstrap-windows.log` is the log of building the Windows compiler. `H0/windows-abi.log` is
upstream's own Windows ABI test run against that compiler.
