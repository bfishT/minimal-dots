function dot --description '操作 ~/.dotfiles（bare repo，work-tree = $HOME）'
    git --git-dir=$HOME/.dotfiles --work-tree=$HOME $argv
end
