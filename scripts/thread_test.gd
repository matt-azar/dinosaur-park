extends RefCounted
## --rowsum: a TICKS line that sums every number of the rows the library's
## jobs write (every guest's, every dinosaur's, goat's and pig's), so that a
## run on one thread and a run on many can be compared to the bit
## (docs/perf/threads.md, workstream H). `run_all.sh` runs
##
##   SAME 60:--threads=1 60:--threads=8 --showcase --crowd=1500 --ticks=2000 --rowsum
##
## and the same for a stocked reserve, and the two must print the same line.
## A difference means a job's chunks read or wrote each other's rows, or drew
## random numbers some other way than by row and tick (jobs.zig, the rules).


static func sum() -> String:
	var k: GuestKernel = GuestDraw.kernel
	var guests := PackedFloat64Array()
	var n := 0
	for v in Game.visitors:
		if not is_instance_valid(v):
			continue
		n += 1
		for f in GuestDraw.ROW:
			guests.append(k.get_f(v._gid, f))
	var core := Native.core()
	return "rows guests=%d %x animals=%x dinos=%d stock=%d money=%d" % [
		n, hash(guests.to_byte_array()), int(core.call("rows_sum")),
		Game.dinosaurs.size(), Game.livestock.count(), Game.money]
