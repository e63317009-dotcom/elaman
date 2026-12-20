from pathlib import Path

path = Path(r"mobile\lib\screens\auth_screens.dart")
text = path.read_text(encoding="utf-8")

# 1. Add _selectedRole state in _RegisterScreenState
if "String _selectedRole =" not in text:
    anchor = (
        "  bool _obscurePassword = true;\n"
        "  bool _obscureConfirmation = true;"
    )
    assert anchor in text, "State anchor not found"
    text = text.replace(
        anchor,
        anchor + "\n  String _selectedRole = 'passenger';",
        1,
    )

# 2. Pass role to _authService.register
old_call = (
    "        phone: _phoneController.text.trim(),\n"
    "        password: _passwordController.text,\n"
    "      );"
)
new_call = (
    "        phone: _phoneController.text.trim(),\n"
    "        password: _passwordController.text,\n"
    "        role: _selectedRole,\n"
    "      );"
)
if "role: _selectedRole" not in text:
    assert old_call in text, "Register call block not found"
    text = text.replace(old_call, new_call, 1)

# 3. Insert role dropdown right after _phoneController field
phone_block = (
    "              _AuthTextField(\n"
    "                controller: _phoneController,\n"
    "                label: 'Phone number',\n"
    "                hint: '+251 9XX XXX XXX',\n"
    "                prefixIcon: Icons.phone_outlined,\n"
    "                keyboardType: TextInputType.phone,\n"
    "                textInputAction: TextInputAction.next,\n"
    "                autofillHints: const [AutofillHints.telephoneNumber],\n"
    "                enabled: !_isSubmitting,\n"
    "                validator: _AuthValidators.phone,\n"
    "              ),\n"
    "              const SizedBox(height: 16),"
)
role_block = (
    phone_block
    + "\n              DropdownButtonFormField<String>(\n"
    + "                initialValue: _selectedRole,\n"
    + "                decoration: const InputDecoration(\n"
    + "                  labelText: 'Account Role',\n"
    + "                  prefixIcon: Icon(Icons.badge_outlined),\n"
    + "                  border: OutlineInputBorder(),\n"
    + "                ),\n"
    + "                items: const <DropdownMenuItem<String>>[\n"
    + "                  DropdownMenuItem<String>(\n"
    + "                    value: 'passenger',\n"
    + "                    child: Text('Passenger'),\n"
    + "                  ),\n"
    + "                  DropdownMenuItem<String>(\n"
    + "                    value: 'driver',\n"
    + "                    child: Text('Driver'),\n"
    + "                  ),\n"
    + "                  DropdownMenuItem<String>(\n"
    + "                    value: 'admin',\n"
    + "                    child: Text('Admin'),\n"
    + "                  ),\n"
    + "                ],\n"
    + "                onChanged: _isSubmitting\n"
    + "                    ? null\n"
    + "                    : (String? value) {\n"
    + "                        if (value != null) {\n"
    + "                          setState(() => _selectedRole = value);\n"
    + "                        }\n"
    + "                      },\n"
    + "              ),\n"
    + "              const SizedBox(height: 16),"
)
if "'Account Role'" not in text:
    assert phone_block in text, "Phone block not found"
    text = text.replace(phone_block, role_block, 1)

path.write_text(text, encoding="utf-8")
print("Role added successfully.")