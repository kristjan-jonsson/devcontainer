FROM mcr.microsoft.com/dotnet/sdk:11.0

ARG USERNAME=claude
ARG USER_UID=1000
ARG USER_GID=1000
ARG TZ=Etc/UTC
ENV TZ=$TZ \
    DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1 \
    DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      sudo git curl ca-certificates gnupg jq less procps unzip zsh tmux \
      nftables dnsutils iproute2 ripgrep fzf gh \
    && rm -rf /var/lib/apt/lists/*

# Replace the image's default 'ubuntu' user (uid 1000) with a non-root 'claude' user.
RUN userdel -r ubuntu 2>/dev/null || true \
    && groupadd --gid $USER_GID $USERNAME \
    && useradd --uid $USER_UID --gid $USER_GID -m -s /bin/zsh $USERNAME \
    && mkdir -p /workspace /home/$USERNAME/.claude \
    && chown -R $USERNAME:$USERNAME /workspace /home/$USERNAME

# Firewall: script + allowlist baked into the image (rebuild to change).
COPY init-firewall.sh /usr/local/bin/init-firewall.sh
COPY allowed-domains.txt /etc/claude-firewall/allowed-domains.txt
RUN chmod 755 /usr/local/bin/init-firewall.sh \
    && echo "$USERNAME ALL=(root) NOPASSWD: /usr/local/bin/init-firewall.sh" > /etc/sudoers.d/claude-firewall \
    && chmod 0440 /etc/sudoers.d/claude-firewall

USER $USERNAME
WORKDIR /workspace

# Claude Code native installer (installs to ~/.local/bin), plus dotnet global tools path.
RUN curl -fsSL https://claude.ai/install.sh | bash
ENV PATH="/home/claude/.local/bin:/home/claude/.dotnet/tools:${PATH}" \
    SHELL=/bin/zsh

# dotnet-script: `dotnet script eval "..."`, `dotnet script foo.csx`
# dotnet-script targets net10.0; let only this tool roll forward to the .NET 11 runtime.
RUN dotnet tool install -g dotnet-script \
    && for f in $(find /home/claude/.dotnet/tools/.store/dotnet-script -name '*.runtimeconfig.json'); do \
         jq '.runtimeOptions.rollForward = "Major"' "$f" > "$f.tmp" && mv "$f.tmp" "$f"; \
       done

CMD ["sleep", "infinity"]
