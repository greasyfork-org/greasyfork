require 'socket'

threshold = ARGV.shift
raise 'CPU threshold and PIDs are required' if threshold.nil? || ARGV.empty?

job = AdminMailer.hot_process(Socket.gethostname, ARGV, threshold).deliver_later
raise 'Failed to enqueue high-CPU alert' unless job
