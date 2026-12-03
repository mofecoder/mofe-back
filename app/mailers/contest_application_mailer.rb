class ContestApplicationMailer < ApplicationMailer
  # 管理者への、新しい申請の知らせ
  def submitted(application)
    @application = application
    admins = User.admin.where.not(email: [nil, '']).pluck(:email)
    mail(to: admins, subject: "[MOFE] コンテスト開催の申請: #{application.name}")
  end

  def approved(application)
    @application = application
    mail(to: application.user.email, subject: "[MOFE] コンテスト開催の申請が承認されました: #{application.name}")
  end

  def rejected(application)
    @application = application
    mail(to: application.user.email, subject: "[MOFE] コンテスト開催の申請について: #{application.name}")
  end
end
