import "@hotwired/turbo-rails"
import { application } from "./controllers/application"
import EditorController from "./controllers/editor_controller"

application.register("editor", EditorController)