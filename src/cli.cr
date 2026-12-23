require "./ameba/cli/cmd"

{% unless flag?(:without_mt) %}
  Fiber::ExecutionContext
    .default
    .resize(Fiber::ExecutionContext.default_workers_count)
{% end %}

begin
  exit Ameba::CLI.exit_code.value
rescue ex
  STDERR.puts "Error: #{ex.message}"
  exit Ameba::CLI::ExitCode::Aborted.value
end
