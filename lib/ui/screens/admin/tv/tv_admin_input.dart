import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';

import '../../../../preference/user_preferences.dart';
import 'tv_admin_access.dart';

/// Keep the row label visible when the TV keyboard covers its field.
class AdminFieldLabel extends InheritedWidget {
  const AdminFieldLabel({super.key, required this.label, required super.child});

  final String label;

  @override
  bool updateShouldNotify(AdminFieldLabel oldWidget) =>
      label != oldWidget.label;
}

// Keep Material's original semantics off TV. Both field types share the
// Moonbest keyboard on TV, including fields inside modal routes.
Widget adminTextField({
  TextEditingController? controller,
  required InputDecoration decoration,
  FocusNode? focusNode,
  TextInputAction? textInputAction,
  TextInputType? keyboardType,
  ValueChanged<String>? onSubmitted,
  ValueChanged<String>? onChanged,
  bool autofocus = false,
  bool obscureText = false,
  bool autocorrect = true,
  bool enableSuggestions = true,
  bool? enabled,
  int? maxLines = 1,
}) => usesTvAdmin
    ? _TvInput(
        controller: controller,
        decoration: decoration,
        focusNode: focusNode,
        keyboardType: keyboardType,
        onSubmitted: onSubmitted,
        onChanged: onChanged,
        autofocus: autofocus,
        obscureText: obscureText,
        enabled: enabled ?? true,
        maxLines: maxLines ?? 5,
      )
    : TextField(
        controller: controller,
        decoration: decoration,
        focusNode: focusNode,
        keyboardType: keyboardType,
        onSubmitted: onSubmitted,
        onChanged: onChanged,
        autofocus: autofocus,
        obscureText: obscureText,
        autocorrect: autocorrect,
        enableSuggestions: enableSuggestions,
        enabled: enabled,
        maxLines: maxLines,
        textInputAction: textInputAction,
      );

Widget adminTextFormField({
  Key? key,
  String? initialValue,
  TextEditingController? controller,
  required InputDecoration decoration,
  TextInputType? keyboardType,
  TextInputAction? textInputAction,
  ValueChanged<String>? onFieldSubmitted,
  ValueChanged<String>? onChanged,
  TextStyle? style,
  FormFieldValidator<String>? validator,
  List<TextInputFormatter>? inputFormatters,
  bool autofocus = false,
  bool obscureText = false,
  bool? enabled,
  int? minLines,
  int? maxLines = 1,
}) => usesTvAdmin
    ? _TvInput(
        key: key,
        controller: controller,
        initialValue: initialValue,
        decoration: decoration,
        keyboardType: keyboardType,
        onSubmitted: onFieldSubmitted,
        onChanged: onChanged,
        autofocus: autofocus,
        obscureText: obscureText,
        validator: validator,
        enabled: enabled ?? true,
        maxLines: maxLines ?? 5,
        style: style,
        formatters: inputFormatters,
      )
    : TextFormField(
        key: key,
        controller: controller,
        initialValue: initialValue,
        decoration: decoration,
        keyboardType: keyboardType,
        onFieldSubmitted: onFieldSubmitted,
        onChanged: onChanged,
        autofocus: autofocus,
        obscureText: obscureText,
        validator: validator,
        enabled: enabled,
        minLines: minLines,
        maxLines: maxLines,
        inputFormatters: inputFormatters,
        style: style,
        textInputAction: textInputAction,
      );

class _TvInput extends StatefulWidget {
  const _TvInput({
    super.key,
    required this.decoration,
    this.initialValue,
    this.controller,
    this.focusNode,
    this.onSubmitted,
    this.onChanged,
    this.keyboardType,
    this.style,
    this.validator,
    this.formatters,
    required this.enabled,
    required this.obscureText,
    required this.autofocus,
    required this.maxLines,
  });
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? initialValue;
  final InputDecoration decoration;
  final TextStyle? style;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onSubmitted, onChanged;
  final FormFieldValidator<String>? validator;
  final List<TextInputFormatter>? formatters;
  final bool autofocus, obscureText, enabled;
  final int maxLines;
  @override
  State<_TvInput> createState() => _TvInputState();
}

class _TvInputState extends State<_TvInput> {
  final _key = GlobalKey<CustomTVTextFieldState>();
  late final _local = TextEditingController(text: widget.initialValue);
  TextEditingController get _controller => widget.controller ?? _local;
  bool _focused = false;
  late TextEditingValue _last;
  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _last = _controller.value;
    _controller.addListener(_edit);
  }

  @override
  void didUpdateWidget(_TvInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      (oldWidget.controller ?? _local).removeListener(_edit);
      _listen();
    }
  }

  void _edit() {
    var value = _controller.value;
    if (value.text == _last.text) return;
    for (final formatter in widget.formatters ?? const <TextInputFormatter>[]) {
      value = formatter.formatEditUpdate(_last, value);
    }
    final changed = value.text != _last.text;
    _last = value;
    if (value != _controller.value) _controller.value = value;
    if (changed) widget.onChanged?.call(value.text);
  }

  @override
  void dispose() {
    _controller.removeListener(_edit);
    _local.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final numeric = widget.keyboardType?.index == TextInputType.number.index;
    final label =
        widget.decoration.labelText ??
        context.dependOnInheritedWidgetOfExactType<AdminFieldLabel>()?.label;
    final unit = widget.decoration.suffixText;
    final di = GetIt.instance;
    return InkWell(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      canRequestFocus: widget.enabled,
      onFocusChange: (v) => setState(() => _focused = v),
      onTap: widget.enabled ? () => _key.currentState?.openKeyboard() : null,
      child: InputDecorator(
        isFocused: _focused,
        decoration: widget.decoration.copyWith(
          floatingLabelBehavior: FloatingLabelBehavior.always,
          enabled: widget.enabled,
        ),
        child: IgnorePointer(
          ignoring: !widget.enabled,
          child: CustomTVTextField(
            key: _key,
            controller: _controller,
            isFocused: _focused,
            useRootNavigator: false,
            popParentOnKeyboardClose: false,
            textStyle: widget.style ?? Theme.of(context).textTheme.bodyLarge,
            hint: widget.decoration.hintText ?? '',
            keyboardLabel:
                label != null && unit != null && !label.contains(unit)
                ? '$label · $unit'
                : label ?? unit,
            keyboardStyle: di.isRegistered<UserPreferences>()
                ? di<UserPreferences>().get(UserPreferences.keyboardStyle)
                : KeyboardStyle.docked,
            keyboardType: numeric
                ? KeyboardType.numeric
                : KeyboardType.alphabetic,
            inputPurpose: widget.obscureText
                ? InputPurpose.password
                : numeric
                ? InputPurpose.numeric
                : InputPurpose.text,
            textFieldType: widget.obscureText
                ? TextFieldType.password
                : TextFieldType.other,
            maxLines: widget.maxLines,
            validator: widget.validator,
            borderWidth: 0,
            focusedBorderWidth: 0,
            backgroundColor: Colors.transparent,
            borderColor: Colors.transparent,
            focusedBorderColor: Colors.transparent,
            contentPadding: EdgeInsets.zero,
            onFieldSubmitted: widget.onSubmitted,
          ),
        ),
      ),
    );
  }
}
