# Make the Tide prompt follow light/dark mode (Ghostty switches theme with the
# OS). Foregrounds use the ANSI palette so they follow the terminal theme;
# backgrounds are picked from the OS appearance.
# Variables are exported (-gx) because Tide renders the prompt in a background
# fish process that only inherits exported and universal variables.
status is-interactive; or return

# Segment backgrounds need a subtle shade that no ANSI palette color provides in
# both themes, so pick one from the macOS appearance. Re-checked before every
# prompt so a running shell follows the OS when it flips.
function _tide_adaptive_bg --on-event fish_prompt
    if defaults read -g AppleInterfaceStyle &>/dev/null
        set -f bg 1C1C1C
    else
        set -f bg EAEEF2
    end
    test "$tide_pwd_bg_color" = $bg; and return
    for v in (set --names | string match -r '^tide_.*_bg_color.*')
        set -gx $v $bg
    end
end
_tide_adaptive_bg

set -gx tide_character_color green
set -gx tide_character_color_failure red
set -gx tide_prompt_color_frame_and_connection brblack
set -gx tide_prompt_color_separator_same_color brblack

set -gx tide_pwd_color_anchors brblue
set -gx tide_pwd_color_dirs blue
set -gx tide_pwd_color_truncated_dirs brblack

set -gx tide_git_color_branch green
set -gx tide_git_color_upstream green
set -gx tide_git_color_stash green
set -gx tide_git_color_dirty yellow
set -gx tide_git_color_staged yellow
set -gx tide_git_color_untracked blue
set -gx tide_git_color_conflicted red
set -gx tide_git_color_operation red

set -gx tide_cmd_duration_color brblack
set -gx tide_context_color_default yellow
set -gx tide_context_color_ssh yellow
set -gx tide_context_color_root red
set -gx tide_jobs_color green

# Items whose default colors are near-white and unreadable on a light background
set -gx tide_os_color normal
set -gx tide_crystal_color normal
set -gx tide_private_mode_color normal
set -gx tide_bun_color normal
