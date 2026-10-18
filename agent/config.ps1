# Shared configuration for the Qwen worker loop.
$script:Cfg = [ordered]@{
    RepoRoot      = 'X:\dev\qwen-lab'
    WorktreeRoot  = 'X:\dev\qwen-lab.worktrees'
    GitHubRepo    = 'phoennixnova/qwen-lab'
    ModelId       = 'qwen/qwen3-coder-30b'
    LmStudioBase  = 'http://localhost:1234/v1'
    BaseBranch    = 'main'
    BranchPrefix  = 'qwen/task-'
    TestCommand   = 'python -m pytest -q'
    WorkerTimeout = 1800     # seconds; guards against tool-call hangs
    PollSeconds   = 30
    Labels        = [ordered]@{
        Queued   = 'agent:queued'
        Claimed  = 'agent:claimed'
        Review   = 'agent:review'
        Blocked  = 'agent:blocked'
    }
}
