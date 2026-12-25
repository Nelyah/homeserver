export EDITOR=nvim VISUAL=nvim
export CARGO_HOME="$HOME/.cargo" RUSTUP_HOME="$HOME/.rustup" GOPATH="$HOME/.local/share/go"
git_repo_path=@REPOSITORY@
services_directory="$git_repo_path/services"
if [ "$(id -u)" -ne 0 ]; then
    case ":$PATH:" in
        *":$git_repo_path/bin:"*) ;;
        *) export PATH="$git_repo_path/bin:$PATH" ;;
    esac
fi
alias cdd="cd $git_repo_path"
alias cddd="cd $services_directory"
alias cdn="cd $services_directory/nextcloud"
alias cdw="cd $services_directory/wordpress"
if [ -n "${ZSH_VERSION-}" ]; then
    case "$-" in
        *i*)
            __svc_completion_precmd() {
                if type compdef >/dev/null 2>&1 && command -v svc >/dev/null 2>&1; then
                    eval "$(svc --show-completion)"
                    add-zsh-hook -d precmd __svc_completion_precmd
                    unfunction __svc_completion_precmd
                fi
            }
            autoload -Uz add-zsh-hook
            add-zsh-hook precmd __svc_completion_precmd
            ;;
    esac
fi
