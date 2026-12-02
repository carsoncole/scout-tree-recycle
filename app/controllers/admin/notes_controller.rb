class Admin::NotesController < Admin::BaseController
  before_action :set_note, only: %i[show edit update destroy]
  before_action :authorize_note!, only: %i[edit update destroy]

  def index
    @pagy, @notes = pagy(Note.includes(:user).recent_first)
  end

  def show
    redirect_to admin_notes_path(anchor: helpers.dom_id(@note))
  end

  def new
    @note = Note.new
  end

  def edit
  end

  def create
    @note = Current.user.notes.build(note_params)

    if @note.save
      redirect_to admin_notes_path, notice: "Note was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def update
    if @note.update(note_params)
      redirect_to admin_notes_path, notice: "Note was successfully updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @note.destroy!
    redirect_to admin_notes_path, notice: "Note was successfully deleted.", status: :see_other
  end

  private

  def set_note
    @note = Note.find(params[:id])
  end

  def authorize_note!
    return if @note.user == Current.user || Current.user.admin?

    redirect_to admin_notes_path, alert: "You are not authorized to modify this note."
  end

  def note_params
    params.require(:note).permit(:body)
  end
end
