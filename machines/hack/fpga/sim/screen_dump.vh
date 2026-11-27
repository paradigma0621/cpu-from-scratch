// Grava a memória de vídeo (`SCREEN_MEM) como imagem PBM 512x256.
// PBM abre em qualquer visualizador de imagens (eog, gimp, feh...).
task dump_screen(input [8*256-1:0] path);
    integer fd, r, c;
    reg [15:0] w;
    begin
        fd = $fopen(path, "w");
        $fwrite(fd, "P1\n512 256\n");
        for (r = 0; r < 256; r = r + 1) begin
            for (c = 0; c < 512; c = c + 1) begin
                w = `SCREEN_MEM[r * 32 + c / 16];
                $fwrite(fd, "%0d", w[c % 16]);
            end
            $fwrite(fd, "\n");
        end
        $fclose(fd);
    end
endtask
