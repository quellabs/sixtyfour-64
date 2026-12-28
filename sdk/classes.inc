; The system's classes programs may use (docs/plan.md, "Objects in machine
; code"): each a table of six entry points (view.inc's CLASS_ entries), at
; CLASS_TABLE (MAIN_ROOM + $0100, in the desktop's room) + 12 * its
; number, in the order given here. Classes are only ever
; added at the end, raising API_VERSION (tag.inc), so files built for an
; older system keep working. There is room for 16.
;
; Whoever includes this defines CLASS: the desktop builds each table from
; its methods (src/desk/room.s), a program takes the table's address under
; its name (sixtyfour.inc). A program's own class may use the system's
; methods: they are in the desktop's jump table under the same names.

        CLASS   view_class, view_draw, view_handle_event, view_set_state, view_change_bounds, view_valid, view_shutdown
        CLASS   group_class, view_draw, group_handle_event, group_set_state, group_change_bounds, group_valid, view_shutdown
        CLASS   window_class, view_draw, window_handle_event, window_set_state, group_change_bounds, group_valid, view_shutdown
        CLASS   frame_class, draw_frame, frame_handle_event, frame_set_state, view_change_bounds, view_valid, view_shutdown
        CLASS   dialog_class, view_draw, dialog_handle_event, window_set_state, group_change_bounds, group_valid, view_shutdown
        CLASS   static_text_class, draw_static_text, view_handle_event, view_set_state, view_change_bounds, view_valid, view_shutdown
        CLASS   label_class, draw_label, label_handle_event, view_set_state, view_change_bounds, view_valid, view_shutdown
        CLASS   button_class, draw_button, button_handle_event, focus_set_state, view_change_bounds, view_valid, view_shutdown
        CLASS   input_line_class, draw_input_line, input_handle_event, input_set_state, view_change_bounds, view_valid, view_shutdown
        CLASS   cluster_class, draw_cluster, cluster_handle_event, focus_set_state, view_change_bounds, view_valid, view_shutdown
        CLASS   document_class, view_draw, doc_handle_event, window_set_state, group_change_bounds, doc_valid, view_shutdown
