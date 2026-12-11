package main

import "core:fmt"
import "core:os"
import "core:strings"

SNAPSHOT_BRANCH_PREFIX :: "snapshot/lighten-"

// One product version, independent of compiler, case-format and vendor versions.
valid_project_version :: proc(version: string) -> bool {
	if len(version) == 0 || len(version) > 64 {return false}
	parts := strings.split(version, ".")
	defer delete(parts)
	if len(parts) != 3 {return false}
	for part in parts {
		if len(part) == 0 || len(part) > 1 && part[0] == '0' {return false}
		for c in part {if c < '0' || c > '9' {return false}}
	}
	return true
}

project_version :: proc() -> string {
	version := strings.trim_space(read("VERSION"))
	if !valid_project_version(version) {fail("VERSION must contain a normalized MAJOR.MINOR.PATCH, without a v prefix or leading zeros.")}
	return version
}

snapshot_branch :: proc(version: string) -> string {
	return fmt.aprintf("%s%s", SNAPSHOT_BRANCH_PREFIX, version)
}

current_branch :: proc() -> string {
	state, output, stderr, err := os.process_exec({command = []string{"git", "branch", "--show-current"}}, context.allocator)
	defer delete(stderr)
	if err != nil || !state.success {delete(output); fail("Cannot read the current Git branch. Run from the repository root.")}
	branch := strings.clone(strings.trim_space(string(output)))
	delete(output)
	return branch
}

// Artifact checks work in source archives and ordinary feature branches, while
// a versioned snapshot branch must agree with the canonical product version.
check_snapshot_branch :: proc(required := false) {
	if !required && !os.exists(".git") {return}
	branch := current_branch()
	defer delete(branch)
	if !required && !strings.has_prefix(branch, SNAPSHOT_BRANCH_PREFIX) {return}
	expected := snapshot_branch(project_version())
	if branch != expected {
		fail(fmt.aprintf("Branch %q does not match VERSION. Expected %q; rename with git branch -m using the branch-name command's output.", branch, expected))
	}
}
