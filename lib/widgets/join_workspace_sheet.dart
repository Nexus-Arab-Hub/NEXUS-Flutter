import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class JoinWorkspaceSheet extends StatefulWidget {
  const JoinWorkspaceSheet({super.key});

  @override
  State<JoinWorkspaceSheet> createState() => _JoinWorkspaceSheetState();
}

class _JoinWorkspaceSheetState extends State<JoinWorkspaceSheet> {
  final TextEditingController _codeController = TextEditingController();

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _codeController.text.trim().toUpperCase();

    if (code.length != 8) {
      return;
    }

    Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final code = _codeController.text.trim();
    final canJoin = code.length == 8;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Join Workspace',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1A1C1E),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, color: Color(0xFF1A1C1E)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              '8-Character Join Code',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Color(0xFF1A1C1E),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _codeController,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
              textCapitalization: TextCapitalization.characters,
              maxLength: 8,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                UpperCaseTextFormatter(),
              ],
              decoration: InputDecoration(
                hintText: 'E.G. A1B2C3D4',
                hintStyle: const TextStyle(
                  color: Color(0xFF9AA0A6),
                  fontSize: 14,
                  letterSpacing: 1.2,
                ),
                counterText: '',
                filled: true,
                fillColor: const Color(0xFFF3F4F6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
              ),
              style: const TextStyle(
                fontSize: 15,
                letterSpacing: 1.4,
                fontWeight: FontWeight.w500,
                color: Color(0xFF1A1C1E),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Ask your instructor or workspace admin for the code.',
              style: TextStyle(
                fontSize: 12,
                color: Color(0xFF6B4A4A),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: canJoin ? _submit : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7D0418),
                  disabledBackgroundColor: const Color(0xFFBFA0A5),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  'Join Workspace',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
    );
  }
}
