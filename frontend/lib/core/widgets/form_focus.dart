import 'package:flutter/widgets.dart';

/// TAQ-335: closes the keyboard when a tap lands outside every text field. A tap on another text
/// field is inside the shared text-field tap region, so moving between fields (or typing) keeps it.
void unfocusOnTapOutside(PointerDownEvent event) => FocusManager.instance.primaryFocus?.unfocus();
