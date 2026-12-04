function pdf --description 'Open PDF (or any file/URL) in Zen browser from the terminal'
    # usage: pdf file.pdf            -> opens in Zen's built-in PDF viewer
    #        pdf *.pdf              -> multiple tabs
    #        pdf https://x.com/a.pdf
    #        PDF_OPENER=zathura pdf a.pdf   -> one-off override
    set -l opener zen-browser
    set -q PDF_OPENER; and set opener $PDF_OPENER

    if test (count $argv) -eq 0
        echo "usage: pdf <file.pdf|url> ..." >&2
        return 1
    end

    set -l targets
    for a in $argv
        if test -f $a
            set -a targets (realpath -- $a)
        else
            set -a targets $a
        end
    end

    if not command -q $opener
        echo "pdf: opener '$opener' not found" >&2
        return 1
    end

    # detach so the shell prompt comes back immediately
    command setsid $opener $targets >/dev/null 2>&1 &
    disown 2>/dev/null
end
