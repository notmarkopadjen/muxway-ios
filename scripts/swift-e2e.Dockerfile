# The pinned Swift toolchain with what the end-to-end suite starts beside it: tmux for the
# throwaway server the test agent exposes, git for the changes tests. Built locally by
# scripts/swift.sh when MUXWAY_E2E is set; nothing is pushed anywhere.
FROM swift:6.4.2@sha256:0384f00cf80f81064a907c249a0ad56a1648906f65075a95b1827e88de666e21
RUN apt-get update && apt-get install -y --no-install-recommends tmux git && rm -rf /var/lib/apt/lists/*
