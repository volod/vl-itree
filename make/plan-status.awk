# Print "make plan-status" from docs/impl/plan.md: tasks per lane and status, and the next task of
# each lane: the first required task whose "Requires" names no open task, else the first optional
# one. Structure checks live in tests/test-repository.sh.
/^## / { lane = substr($0, 4); if (!(lane in seen)) { seen[lane] = 1; lanes[++nl] = lane }; next }
/^#### / {
	id = substr($0, 6); opt = sub(/ *\(optional\)$/, "", id)
	tasks[++nt] = id; tlane[id] = lane; optional[id] = opt; open[id] = 1
	next
}
/^- Agent status: / && nt { status[tasks[nt]] = substr($0, 17) }
/^- Requires: / && nt { requires[tasks[nt]] = $0 }
END {
	for (l = 1; l <= nl; l++) {
		lane = lanes[l]; n = 0; split("", count); next_id = ""; next_opt = ""; waits = 0
		for (t = 1; t <= nt; t++) {
			id = tasks[t]
			if (tlane[id] != lane) continue
			n++; count[status[id]]++
			waiting = 0
			for (o in open) if (index(requires[id], "`" o "`")) waiting = 1
			if (waiting) { waits++; continue }
			if (!optional[id] && next_id == "") next_id = id
			if (optional[id] && next_opt == "") next_opt = id " (optional)"
		}
		summary = ""
		for (s in count) summary = summary (summary == "" ? "" : ", ") s " " count[s]
		printf "%s: %d%s\n", lane, n, (n ? " (" summary ")" : "")
		if (next_id == "") next_id = next_opt
		if (next_id != "") printf "  next: %s\n", next_id
		else if (waits) printf "  next: none, %d waiting on Requires\n", waits
	}
}
