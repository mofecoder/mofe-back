namespace :code_tests do
  desc '7 日より古いコードテストを、source バケットのソースとあわせて削除する'
  task cleanup: :environment do
    expired = CodeTest.expired
    count = 0
    expired.find_each do |code_test|
      Utils::GoogleCloudStorageClient.delete_source(code_test.path)
      code_test.destroy!
      count += 1
    end
    puts "古いコードテストを #{count} 件削除しました"
  end

  desc 'source_size が無いコードテストのソースのサイズを source バケットから埋める（7 日で消えるので流さなくてもよい）'
  task backfill_source_size: :environment do
    updated = 0
    missing = 0
    CodeTest.where(source_size: nil).find_each do |code_test|
      size = Utils::GoogleCloudStorageClient.source_size(code_test.path)
      if size.nil?
        missing += 1
        next
      end
      code_test.update_columns(source_size: size)
      updated += 1
    end
    puts "コードテストのソースのサイズを #{updated} 件埋めました（ソースが見つからないもの #{missing} 件）"
  end
end
