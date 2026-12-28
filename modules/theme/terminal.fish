# The escape codes garble tmux and zellij.
if test -z "$TMUX"; and test -z "$ZELLIJ"
    function __paint -a code hex
        printf '\033]%s;rgb:%s/%s/%s\033\\' $code (string sub -l 2 -- $hex) (string sub -s 3 -l 2 -- $hex) (string sub -s 5 -- $hex)
    end

    # The 22-colour base16 terminal palette, indexed by colour number.
    set -l palette \
        {{base00-hex}} {{base08-hex}} {{base0B-hex}} {{base0A-hex}} \
        {{base0D-hex}} {{base0E-hex}} {{base0C-hex}} {{base05-hex}} \
        {{base03-hex}} {{base08-hex}} {{base0B-hex}} {{base0A-hex}} \
        {{base0D-hex}} {{base0E-hex}} {{base0C-hex}} {{base07-hex}} \
        {{base09-hex}} {{base0F-hex}} {{base01-hex}} {{base02-hex}} \
        {{base04-hex}} {{base06-hex}}
    set -l i 0
    for hex in $palette
        __paint "4;$i" $hex
        set i (math $i + 1)
    end
    __paint 10 {{base05-hex}}
    __paint 11 {{base00-hex}}
    printf '\033]12;7\033\\'
    functions --erase __paint
end

set -g fish_color_autosuggestion {{base03-hex}}
set -g fish_color_cancel -r
set -g fish_color_command green
set -g fish_color_comment {{base03-hex}}
set -g fish_color_cwd green
set -g fish_color_cwd_root red
set -g fish_color_end brblack
set -g fish_color_error red
set -g fish_color_escape yellow
set -g fish_color_history_current --bold
set -g fish_color_host normal
set -g fish_color_match --background=brblue
set -g fish_color_normal normal
set -g fish_color_operator blue
set -g fish_color_param {{base04-hex}}
set -g fish_color_quote yellow
set -g fish_color_redirection cyan
set -g fish_color_search_match bryellow --background={{base02-hex}}
set -g fish_color_selection white --bold --background={{base02-hex}}
set -g fish_color_status red
set -g fish_color_user brgreen
set -g fish_color_valid_path --underline
set -g fish_pager_color_completion normal
set -g fish_pager_color_description yellow --dim
set -g fish_pager_color_prefix white --bold
set -g fish_pager_color_progress brwhite --background=cyan
