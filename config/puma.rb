# This configuration file will be evaluated by Puma. The top-level methods that
# are invoked here are part of Puma's configuration DSL. For more information
# about methods provided by the DSL, see https://puma.io/puma/Puma/DSL.html.

# Puma starts a configurable number of processes (workers) and each process
# serves each request in a thread from an internal thread pool.

# The ideal number of threads per worker depends both on how much time the
# application spends waiting for IO operations and on how much you wish to
# prioritize throughput over latency.
#
# You can control the number of workers using ENV["WEB_CONCURRENCY"]. You
# should only set this value when you want to run 2 or more workers. The
# default is already 1.
#
# The ideal number of threads per worker depends both on how much time the
# application spends waiting for IO operations and on how much you wish to
# prioritize throughput over latency.
#
# As a rule of thumb, increasing the number of threads will increase how much
# traffic a given process can handle (throughput), but due to CRuby's
# Global VM Lock (GVL) it has diminishing returns and will degrade the
# response time (latency) of the application.
#
# The default is set to 3 threads as it's deemed a decent compromise between
# throughput and latency for the average Rails application.
#
# Any libraries that use a connection pool or another resource pool should
# be configured to provide at least as many connections as the number of
# threads. This includes Active Record's `pool` parameter in `database.yml`.
threads_count = ENV.fetch("RAILS_MAX_THREADS", 5)
threads threads_count, threads_count

# development 以外 (本番など) は nginx の upstream から接続できるよう unix ソケットで
# 待ち受ける。development は `port` (default 3000) で待ち受ける。
# (Puma 5 以降 daemonize は廃止されたため、常駐化は systemd などに任せる)
# NOTE: `puma -C config/puma.rb` で直接起動すると Rails は未ロードなので、
#       Rails.env / Rails.root ではなく ENV と __dir__ を使う。
app_root = File.expand_path("..", __dir__)

if ENV.fetch("RAILS_ENV", "development") == "development"
  port ENV.fetch("PORT", 3000)
else
  bind "unix://#{app_root}/tmp/sockets/puma.sock"
  workers ENV.fetch("WEB_CONCURRENCY", 4)
  stdout_redirect "#{app_root}/log/stdout", "#{app_root}/log/stderr", true
end

# Allow puma to be restarted by `bin/rails restart` command.
# 巨大なリクエストボディを受け付けない (最大はテストケースの zip = Limits::MAX_ZIP_BYTES の 64 MiB + 余白)。
# puma は Rails より先に読まれるので Limits は参照できない
http_content_length_limit 65 * 1024 * 1024

plugin :tmp_restart

# Run the Solid Queue supervisor inside of Puma for single-server deployments
plugin :solid_queue if ENV["SOLID_QUEUE_IN_PUMA"]

# Specify the PID file. Defaults to tmp/pids/server.pid in development.
# In other environments, only set the PID file if requested.
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]
