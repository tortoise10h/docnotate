module CommentPayloadable
  extend ActiveSupport::Concern

  private

  def set_comment_payload
    snapshot = @document.comment_snapshot
    @comment_payload = snapshot.payload
    @general_comments = snapshot.general_comments
    @archived_comments_by_version = snapshot.archived_comments_by_version
    @unresolved_archived_count = snapshot.unresolved_archived_count
  end
end
