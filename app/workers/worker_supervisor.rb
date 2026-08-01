class WorkerSupervisor
  WORKERS = [SummaryWorker, MailWorker].freeze

  def self.start
    new.start
  end

  def start
    Rails.logger.info "[WorkerSupervisor] Starting #{WORKERS.size} workers"

    @threads = WORKERS.map do |worker_class|
      Thread.new do
        # with_connection でのラップをやめ、ワーカー内で都度接続する
        worker_class.new.run
      rescue => e
        Rails.logger.error "[WorkerSupervisor] #{worker_class} thread died: #{e.message}"
      end
    end

    Thread.new do
      loop do
        sleep 30
        restart_dead_threads
      end
    end
  end

  private

  def restart_dead_threads
    @threads.each_with_index do |thread, i|
      next if thread.alive?

      worker_class = WORKERS[i]
      Rails.logger.warn "[WorkerSupervisor] Restarting #{worker_class}"

      @threads[i] = Thread.new do
        worker_class.new.run
      rescue => e
        Rails.logger.error "[WorkerSupervisor] #{worker_class} restart failed: #{e.message}"
      end
    end
  end
end