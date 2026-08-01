# Rails 起動時にワーカースレッドを自動起動する
Rails.application.config.after_initialize do
  next if defined?(Rails::Console)
  WorkerSupervisor.start
  Rails.logger.info "[Workers] WorkerSupervisor started"
end