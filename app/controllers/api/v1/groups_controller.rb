
class Api::V1::GroupsController < ApplicationController
  before_action :authenticate_api_v1_user!

  def create
    group = Group.new(group_params.merge(user_id: current_api_v1_user.id))

    if group.save
      group.users << current_api_v1_user

      render json: {
        message: "グループが正常に作成されました",
        group: group
      }, status: :created
    else
      logger.error group.errors.full_messages

      render json: {
        errors: "グループの作成に失敗しました。"
      }, status: :unprocessable_entity
    end
  end

  def index
    groups = current_api_v1_user.groups.includes(:users, :plans)

    render json: groups.as_json(
      include: [:users, :plans]
    ), status: :ok
  end

  def show
    # ログインユーザーが所属するグループを取得
    group = current_api_v1_user.groups.find(params[:id])

    # メンバー一覧（画像URL付き）
    users_with_images = group.users.map do |user|
      {
        id: user.id,
        name: user.name,
        image: user.image.attached? ?
          Rails.application.routes.url_helpers.rails_blob_path(
            user.image,
            only_path: true
          ) : nil
      }
    end

    # 最新の確定済みスケジュールを取得
    latest_schedule = group.schedules.order(created_at: :desc).first

    # 最新スケジュールより後に作成されたプランだけを取得
    target_plans = if latest_schedule
      group.plans
           .where("created_at > ?", latest_schedule.created_at)
           .order(created_at: :desc)
    else
      group.plans.order(created_at: :desc)
    end

    # プラン一覧と投票数を取得
    plans_with_votes = target_plans.map do |plan|
      {
        id: plan.id,
        title: plan.title,
        vote_count: plan.votes.count,
        is_winner: plan.is_winner
      }
    end

    # グループ情報を返す
    render json: {
      id: group.id,
      name: group.name,
      share_token: group.share_token,
      user_id: group.user_id,
      is_owner: group.user_id == current_api_v1_user.id,
      created_at: group.created_at,
      updated_at: group.updated_at,
      users: users_with_images,
      plans: plans_with_votes,
      deadline: group.deadline,
      schedules_count: group.schedules.count
    }, status: :ok

  rescue => e
    logger.error "Groups Show Error: #{e.message}"

    render json: {
      error: e.message
    }, status: :internal_server_error
  end

  def update
    group = current_api_v1_user.groups.find(params[:id])
    permitted_params = group_params
    
    # 投票期限の設定・変更はグループ作成者のみ許可
     if permitted_params.key?(:deadline) &&
       group.user_id != current_api_v1_user.id
       
       render json: {
        errors: ["投票期限を設定・変更できるのはグループ作成者のみです。"]
        }, status: :forbidden
        
        return
      end
      
      if group.update(permitted_params)
        render json: {
          message: "グループ情報が正常に更新されました",
          group: group
          }, status: :ok
      else
        render json: {
          errors: group.errors.full_messages
        }, status: :unprocessable_entity
      end
    end

  def join
    # 招待トークンに一致するグループを取得
    group = Group.find_by(share_token: params[:token])

    if group
      # すでに参加しているか確認
      if group.users.include?(current_api_v1_user)
        render json: {
          message: "既にグループに参加しています",
          group_name: group.name
        }, status: :ok
      else
        # グループに参加
        group.users << current_api_v1_user

        render json: {
          message: "グループに参加しました！",
          group_name: group.name
        }, status: :ok
      end
    else
      # 招待トークンが無効な場合
      render json: {
        errors: "無効な招待リンクです。"
      }, status: :not_found
    end
  end

  private

  def group_params
    params.require(:group).permit(:name, :share_token, :deadline)
  end
end
