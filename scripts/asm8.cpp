// =============================================================================
// asm8.cpp  -  tiny assembler for the RISC8 CPU (C++17, standard library only)
// -----------------------------------------------------------------------------
// Build once:   g++ -std=c++17 -O2 -o scripts/asm8 scripts/asm8.cpp
// Use:          ./scripts/asm8 programs/boot_echo.asm src/prog_rom.v
//
// Reads an assembly file and writes prog_rom.v, a combinational ROM
// (one 'case' line per instruction, with the source line as a comment).
// =============================================================================
#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <map>
#include <regex>
#include <sstream>
#include <string>
#include <vector>

namespace {

const int ROM_SIZE = 256;

const std::map<std::string, int> OPS = {
    {"NOP", 0x0}, {"ADD", 0x1}, {"SUB", 0x2}, {"AND", 0x3}, {"OR", 0x4},
    {"XOR", 0x5}, {"SHL", 0x6}, {"SHR", 0x7}, {"LDI", 0x8}, {"ADDI", 0x9},
    {"LD", 0xA}, {"ST", 0xB}, {"BEQZ", 0xC}, {"BNEZ", 0xD}, {"JMP", 0xE},
    {"HALT", 0xF}};

// number of operands each instruction needs (others: 3)
const std::map<std::string, int> NEED = {
    {"NOP", 0}, {"HALT", 0}, {"JMP", 1}, {"SHL", 2}, {"SHR", 2}, {"LDI", 2},
    {"ADDI", 2}, {"LD", 2}, {"ST", 2}, {"BEQZ", 2}, {"BNEZ", 2}};

struct Line {
    int lineno;
    std::string label;          // may be empty
    std::string mnem;           // empty = label-only line
    std::vector<std::string> ops;
    std::string text;           // cleaned source text for the comment
};

[[noreturn]] void die(int lineno, const std::string& msg) {
    std::cerr << "asm8: line " << lineno << ": " << msg << "\n";
    std::exit(1);
}

std::string trim(const std::string& s) {
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

std::string upper(std::string s) {
    for (char& c : s) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

std::string lower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

// collapse runs of whitespace into single spaces
std::string squeeze(const std::string& s) {
    std::istringstream in(s);
    std::string word, out;
    while (in >> word) out += (out.empty() ? "" : " ") + word;
    return out;
}

int reg(const std::string& tok, int lineno) {
    static const std::regex re("r([0-7])");
    std::smatch m;
    std::string t = lower(trim(tok));
    if (!std::regex_match(t, m, re)) die(lineno, "bad register '" + tok + "' (use r0..r7)");
    return std::stoi(m[1]);
}

int mem(const std::string& tok, int lineno) {
    static const std::regex re("\\[\\s*(r[0-7])\\s*\\]");
    std::smatch m;
    std::string t = lower(trim(tok));
    if (!std::regex_match(t, m, re)) die(lineno, "bad memory operand '" + tok + "' (use [rN])");
    return reg(m[1], lineno);
}

int num(const std::string& tok, const std::map<std::string, int>& labels, int lineno) {
    std::string t = trim(tok);
    auto it = labels.find(t);
    if (it != labels.end()) return it->second;
    long v;
    try {
        size_t pos = 0;
        v = std::stol(t, &pos, 0);                 // base 0: 0x.., 0.., decimal
        if (pos != t.size()) throw std::invalid_argument("junk");
    } catch (...) {
        die(lineno, "bad number or unknown label '" + t + "'");
    }
    if (v < 0 || v > 0xFF) die(lineno, "value " + t + " does not fit in 8 bits");
    return static_cast<int>(v);
}

std::vector<Line> parse(const std::string& path) {
    std::ifstream f(path);
    if (!f) { std::cerr << "asm8: cannot open " << path << "\n"; std::exit(1); }
    std::vector<Line> items;
    std::string raw;
    int lineno = 0;
    while (std::getline(f, raw)) {
        ++lineno;
        std::string line = trim(raw.substr(0, raw.find(';')));
        if (line.empty()) continue;
        Line L{lineno, "", "", {}, ""};
        size_t colon = line.find(':');
        if (colon != std::string::npos) {
            L.label = trim(line.substr(0, colon));
            line = trim(line.substr(colon + 1));
        }
        if (line.empty()) { items.push_back(L); continue; }
        size_t sp = line.find_first_of(" \t");
        L.mnem = upper(line.substr(0, sp));
        if (sp != std::string::npos) {
            std::stringstream rest(line.substr(sp + 1));
            std::string op;
            while (std::getline(rest, op, ',')) L.ops.push_back(trim(op));
        }
        L.text = squeeze(line);
        items.push_back(L);
    }
    return items;
}

}  // namespace

int main(int argc, char** argv) {
    if (argc != 3) {
        std::cerr << "usage: asm8 <program.asm> <prog_rom.v>\n";
        return 1;
    }
    const std::string src = argv[1], out = argv[2];
    std::vector<Line> items = parse(src);

    // pass 1: label addresses
    std::map<std::string, int> labels;
    std::vector<std::string> label_order;
    int pc = 0;
    for (const Line& L : items) {
        if (!L.label.empty()) {
            if (labels.count(L.label)) die(L.lineno, "duplicate label '" + L.label + "'");
            labels[L.label] = pc;
            label_order.push_back(L.label);
        }
        if (!L.mnem.empty()) ++pc;
    }
    if (pc > ROM_SIZE) {
        std::cerr << "asm8: program has " << pc << " instructions, ROM holds " << ROM_SIZE << "\n";
        return 1;
    }

    // pass 2: encode
    std::vector<std::pair<int, std::string>> words;
    for (const Line& L : items) {
        if (L.mnem.empty()) continue;
        auto opit = OPS.find(L.mnem);
        if (opit == OPS.end()) die(L.lineno, "unknown instruction '" + L.mnem + "'");
        const int op = opit->second;
        auto nit = NEED.find(L.mnem);
        const int need = (nit == NEED.end()) ? 3 : nit->second;
        if (static_cast<int>(L.ops.size()) != need)
            die(L.lineno, L.mnem + " needs " + std::to_string(need) + " operand(s), got " +
                              std::to_string(L.ops.size()));
        const std::string& m = L.mnem;
        int w;
        if (m == "NOP" || m == "HALT") {
            w = op << 12;
        } else if (m == "ADD" || m == "SUB" || m == "AND" || m == "OR" || m == "XOR") {
            w = (op << 12) | (reg(L.ops[0], L.lineno) << 9) | (reg(L.ops[1], L.lineno) << 6) |
                (reg(L.ops[2], L.lineno) << 3);
        } else if (m == "SHL" || m == "SHR") {
            w = (op << 12) | (reg(L.ops[0], L.lineno) << 9) | (reg(L.ops[1], L.lineno) << 6);
        } else if (m == "LDI" || m == "ADDI" || m == "BEQZ" || m == "BNEZ") {
            w = (op << 12) | (reg(L.ops[0], L.lineno) << 9) | num(L.ops[1], labels, L.lineno);
        } else if (m == "LD" || m == "ST") {
            w = (op << 12) | (reg(L.ops[0], L.lineno) << 9) | (mem(L.ops[1], L.lineno) << 6);
        } else {  // JMP
            w = (op << 12) | num(L.ops[0], labels, L.lineno);
        }
        words.emplace_back(w, L.text);
    }

    // write the ROM
    std::ofstream f(out);
    if (!f) { std::cerr << "asm8: cannot write " << out << "\n"; return 1; }
    char buf[64];
    f << "// ============================================================================\n";
    f << "// prog_rom.v  -  program ROM for the RISC8 CPU (256 x 16 bits)\n";
    f << "// GENERATED by scripts/asm8 from " << src << "  -  do not edit by hand.\n";
    f << "// Combinational ROM: synthesis turns it into logic gates (no macro needed).\n";
    f << "// Labels: ";
    for (size_t i = 0; i < label_order.size(); ++i) {
        std::snprintf(buf, sizeof buf, "%s=0x%02X", label_order[i].c_str(), labels[label_order[i]]);
        f << (i ? ", " : "") << buf;
    }
    f << "\n";
    f << "// ============================================================================\n";
    f << "`timescale 1ns/1ps\n";
    f << "module prog_rom (\n";
    f << "    input  wire [7:0]  addr,\n";
    f << "    output reg  [15:0] data\n";
    f << ");\n\n";
    f << "    always @(*) begin\n";
    f << "        case (addr)\n";
    for (size_t i = 0; i < words.size(); ++i) {
        std::snprintf(buf, sizeof buf, "            8'h%02X: data = 16'h%04X;   // ",
                      static_cast<unsigned>(i), static_cast<unsigned>(words[i].first));
        f << buf << words[i].second << "\n";
    }
    f << "            default: data = 16'h0000;   // NOP\n";
    f << "        endcase\n";
    f << "    end\n\n";
    f << "endmodule\n";

    std::cout << "asm8: " << words.size() << " instructions -> " << out << "\n";
    return 0;
}
