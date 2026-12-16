// Delegated from document: application.js runs once per full page load
// (data-turbo-eval="false"), so a Turbo Drive render brings a new modal element.
jQuery(document).on('submit', '#changeRequestModal', function() {
  $('#changeRequestModal').modal('hide');
});
