/**
 * @file Entry point of the public API documentation page. It is separate from app.js, so
 * only this page downloads Swagger UI.
 */
import SwaggerUI from "swagger-ui-dist/swagger-ui-es-bundle.js";
import "swagger-ui-dist/swagger-ui.css";
import "../css/api_docs.css";

const root = document.getElementById("swagger-ui");

SwaggerUI({
  url: root.dataset.specUrl,
  domNode: root,
  presets: [SwaggerUI.presets.apis],
  layout: "BaseLayout",
  deepLinking: true,
  tryItOutEnabled: true,
  syntaxHighlight: { theme: "agate" },
});
