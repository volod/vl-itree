# Print "make help": `##@ Section` lines start a section, and `target: ## text` lines list a
# target with its description, in the order the make files are read.
BEGIN {
	FS = ":.*## "
	print "Usage: make <target> [VAR=value]"
}
/^##@ / {
	printf "\n%s\n", substr($0, 5)
	next
}
/^[a-zA-Z0-9_.-]+:.*## / {
	printf "  %-24s %s\n", $1, $2
}
