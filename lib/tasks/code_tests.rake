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
end
