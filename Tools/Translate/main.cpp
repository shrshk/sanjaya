// Turns a request in Hindi or Telugu into English, on this Mac, with AI4Bharat's IndicTrans2.
//
//   translate FOLDER          reads "hi<tab>text" or "te<tab>text" lines, answers each with one line of English
//   translate --shrink A B    writes model A with 8-bit weights to B, a quarter of the size
//
// It says "ready" once the model is in memory. It is a program of its own so that it can end when nobody talks, and so
// that nothing it does can end a session.
#include <ctranslate2/translator.h>
#include <sentencepiece_processor.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <stdexcept>

// The model learned every Indian script in Devanagari letters. Telugu's stand 0x300 further on in Unicode, in the same order.
static std::string devanagari(const std::string& text) {
    std::string out;
    for (size_t i = 0; i < text.size();) {
        const auto lead = static_cast<unsigned char>(text[i]);
        const size_t length = lead < 0x80 ? 1 : lead < 0xE0 ? 2 : lead < 0xF0 ? 3 : 4;
        if (length == 3 && i + 2 < text.size()) {
            uint32_t letter = (lead & 0x0F) << 12 | (text[i + 1] & 0x3F) << 6 | (text[i + 2] & 0x3F);
            i += 3;
            if (letter == 0x200C) continue;  // keeps two letters apart, says nothing
            if (letter >= 0x0C00 && letter <= 0x0C7F) letter -= 0x300;
            out += static_cast<char>(0xE0 | letter >> 12);
            out += static_cast<char>(0x80 | (letter >> 6 & 0x3F));
            out += static_cast<char>(0x80 | (letter & 0x3F));
        } else {
            out += text.substr(i, length);
            i += length;
        }
    }
    return out;
}

// CTranslate2's own file format, version 6, where names end in a zero: each weight table gets a scale for every row and one byte for every number.
static void shrink(const std::string& from, const std::string& to) {
    std::ifstream in(from, std::ios::binary);
    std::ofstream out(to, std::ios::binary);
    in.exceptions(std::ios::failbit | std::ios::badbit);
    out.exceptions(std::ios::failbit | std::ios::badbit);
    const auto u32 = [&] { uint32_t v; in.read(reinterpret_cast<char*>(&v), 4); return v; };
    const auto word = [&] { uint16_t n; in.read(reinterpret_cast<char*>(&n), 2); std::string s(n, 0); in.read(s.data(), n); s.pop_back(); return s; };
    const auto put = [&](auto v) { out.write(reinterpret_cast<const char*>(&v), sizeof v); };
    const auto putWord = [&](const std::string& s) { put(static_cast<uint16_t>(s.size() + 1)); out.write(s.c_str(), s.size() + 1); };

    const uint32_t version = u32();
    if (version != 6) throw std::runtime_error("unknown model file version " + std::to_string(version));
    put(version);
    putWord(word());
    put(u32());
    const uint32_t count = u32();
    std::vector<char> rest;
    struct Table { std::string name; std::vector<uint32_t> shape; uint8_t type; std::vector<char> data; };
    std::vector<Table> tables;
    for (uint32_t i = 0; i < count; ++i) {
        Table t;
        t.name = word();
        uint8_t rank;
        in.read(reinterpret_cast<char*>(&rank), 1);
        for (int d = 0; d < rank; ++d) t.shape.push_back(u32());
        in.read(reinterpret_cast<char*>(&t.type), 1);
        t.data.resize(u32());
        in.read(t.data.data(), t.data.size());
        const bool isWeight = t.name.size() >= 6 && t.name.compare(t.name.size() - 6, 6, "weight") == 0;
        if (!isWeight || rank != 2 || t.type != 0) { tables.push_back(std::move(t)); continue; }
        const auto* values = reinterpret_cast<const float*>(t.data.data());
        const size_t rows = t.shape[0], columns = t.shape[1];
        Table small{t.name, t.shape, 1, std::vector<char>(rows * columns)};
        Table scale{t.name + "_scale", {t.shape[0]}, 0, std::vector<char>(rows * 4)};
        for (size_t r = 0; r < rows; ++r) {
            float most = 0;
            for (size_t c = 0; c < columns; ++c) most = std::max(most, std::fabs(values[r * columns + c]));
            const float by = most == 0 ? 1 : 127 / most;
            reinterpret_cast<float*>(scale.data.data())[r] = by;
            for (size_t c = 0; c < columns; ++c)
                small.data[r * columns + c] = static_cast<char>(static_cast<int8_t>(std::nearbyint(values[r * columns + c] * by)));
        }
        tables.push_back(std::move(small));
        tables.push_back(std::move(scale));
    }
    const uint32_t aliases = u32();
    std::vector<std::pair<std::string, std::string>> names;
    for (uint32_t i = 0; i < aliases; ++i) { auto a = word(); names.emplace_back(a, word()); }
    for (size_t i = 0, n = names.size(); i < n; ++i)
        for (const auto& t : tables)
            if (t.name == names[i].second + "_scale") names.emplace_back(names[i].first + "_scale", t.name);

    put(static_cast<uint32_t>(tables.size()));
    for (const auto& t : tables) {
        putWord(t.name);
        put(static_cast<uint8_t>(t.shape.size()));
        for (const uint32_t d : t.shape) put(d);
        put(t.type);
        put(static_cast<uint32_t>(t.data.size()));
        out.write(t.data.data(), t.data.size());
    }
    put(static_cast<uint32_t>(names.size()));
    for (const auto& [a, b] : names) { putWord(a); putWord(b); }
}

static void serve(const std::string& folder) {
    sentencepiece::SentencePieceProcessor pieces;
    if (!pieces.Load(folder + "/pieces.model").ok()) throw std::runtime_error("no pieces.model");
    ctranslate2::ReplicaPoolConfig pool;
    pool.num_threads_per_replica = 4;
    ctranslate2::Translator translator(folder, ctranslate2::Device::CPU, ctranslate2::ComputeType::INT8, {0}, false, pool);
    ctranslate2::TranslationOptions options;
    options.beam_size = 1;
    options.max_decoding_length = 60;
    const auto english = [&](const std::string& language, const std::string& text) {
        std::vector<std::string> source = {language == "te" ? "tel_Telu" : "hin_Deva", "eng_Latn"}, said;
        pieces.Encode(devanagari(text), &said).IgnoreError();
        source.insert(source.end(), said.begin(), said.end());
        std::string line;
        const auto results = translator.translate_batch({source}, options);
        for (const auto& piece : results[0].output()) line += piece;
        for (size_t at; (at = line.find("\u2581")) != std::string::npos;) line.replace(at, 3, " ");
        std::replace(line.begin(), line.end(), '\n', ' ');
        return line;
    };
    english("hi", "नमस्ते");  // the first one takes longer
    std::cout << "ready" << std::endl;
    for (std::string line; std::getline(std::cin, line);) {
        const size_t tab = line.find('\t');
        std::cout << (tab == std::string::npos ? "" : english(line.substr(0, tab), line.substr(tab + 1))) << std::endl;
    }
}

int main(int count, char** arguments) try {
    if (count == 4 && std::string(arguments[1]) == "--shrink") shrink(arguments[2], arguments[3]);
    else if (count == 2) serve(arguments[1]);
    else return 2;
} catch (const std::exception& problem) {
    std::cerr << "translate: " << problem.what() << std::endl;
    return 1;
}
