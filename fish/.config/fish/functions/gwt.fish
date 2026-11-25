function gwt --description "Switch between git worktrees, or create one: gwt new <branch> [<base>] / gwt mr <iid>"
    switch "$argv[1]"
        case -h --help help
            _gwt_help
        case new
            _gwt_new $argv[2..-1]
        case mr
            _gwt_mr $argv[2..-1]
        case '*'
            _gwt_switch
    end
end

function _gwt_help --description "Show gwt usage"
    echo "gwt - switch between git worktrees, or create one"
    echo
    echo "Usage:"
    echo "  gwt                    Fuzzy-pick an existing worktree and cd into it"
    echo "  gwt new <branch> [<base>]"
    echo "                         Create a worktree for <branch> and cd into it."
    echo "                         Reuses the branch if it exists locally or on"
    echo "                         origin (fetching first); otherwise creates a"
    echo "                         new branch, optionally starting at <base>."
    echo "  gwt mr <iid>           Resolve the source branch of GitLab MR <iid>"
    echo "                         via glab, then do the same as 'gwt new'."
    echo "  gwt --help|-h|help     Show this help"
    echo
    echo "New worktrees are created as siblings of the repo root, named"
    echo "<repo>-<branch-with-slashes-as-dashes>."
end

function _gwt_switch --description "Fuzzy pick an existing worktree and cd into it"
    set -l target (git worktree list \
        | awk '{
            n = split($1, p, "/")
            short = (n > 2 ? p[n-1] "/" : "") p[n]
            rest = substr($0, length($1) + 1)
            print $1 "\t" short rest
        }' \
        | fzf --height 10% --layout=reverse --delimiter='\t' --with-nth=2 \
        | cut -f1)
    if test -n "$target"
        cd "$target"
    end
end

function _gwt_worktree_dir --description "Compute a sibling worktree directory name for a branch"
    set -l branch $argv[1]
    set -l root (git rev-parse --show-toplevel 2>/dev/null)
    if test -z "$root"
        return 1
    end
    set -l parent (path dirname "$root")
    set -l repo (path basename "$root")
    set -l slug (string replace -a "/" "-" "$branch")
    echo "$parent/$repo-$slug"
end

function _gwt_new --description "Create a worktree for a branch (new or existing) and cd into it"
    if test (count $argv) -lt 1
        echo "usage: gwt new <branch> [<base>]" >&2
        return 1
    end
    if not git rev-parse --is-inside-work-tree >/dev/null 2>&1
        echo "gwt: not inside a git repository" >&2
        return 1
    end

    set -l branch $argv[1]
    set -l base $argv[2]

    set -l dir (_gwt_worktree_dir "$branch")
    if test -z "$dir"
        return 1
    end
    if test -e "$dir"
        echo "gwt: $dir already exists" >&2
        return 1
    end

    set -l add_status
    if git show-ref --verify --quiet "refs/heads/$branch"
        # local branch already exists
        git worktree add "$dir" "$branch"
        set add_status $status
    else if git ls-remote --exit-code --heads origin "$branch" >/dev/null 2>&1
        # exists on origin, not yet local: fetch then let git set up tracking
        git fetch origin "$branch"
        and git worktree add "$dir" "$branch"
        set add_status $status
    else if test -n "$base"
        git worktree add "$dir" -b "$branch" "$base"
        set add_status $status
    else
        git worktree add "$dir" -b "$branch"
        set add_status $status
    end

    if test "$add_status" -eq 0
        cd "$dir"
    else
        return $add_status
    end
end

function _gwt_mr --description "Create (or reuse) a worktree for a GitLab MR source branch and cd into it"
    if test (count $argv) -lt 1
        echo "usage: gwt mr <iid>" >&2
        return 1
    end
    set -l iid $argv[1]

    set -l branch (glab mr view "$iid" -F json --jq '.source_branch' 2>/dev/null)
    if test -z "$branch"
        echo "gwt: could not resolve source branch for MR $iid" >&2
        return 1
    end

    _gwt_new "$branch"
end
