/// ssh-keygenで作った、テスト専用の使い捨ての鍵。どのサーバにも登録していない。
enum TestKeys {
    /// Ed25519
    static let ed25519 = """
        -----BEGIN OPENSSH PRIVATE KEY-----
        b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
        QyNTUxOQAAACAQgDQOVQjc0LuE8xtr1LW1rq1NCdE1uV51o84gJ+2RlwAAAJCT6P2rk+j9
        qwAAAAtzc2gtZWQyNTUxOQAAACAQgDQOVQjc0LuE8xtr1LW1rq1NCdE1uV51o84gJ+2Rlw
        AAAEBWIfGUI4c/4FhG1uZBnk7mPguHF2zIVfp9QvT8lpLschCANA5VCNzQu4TzG2vUtbWu
        rU0J0TW5XnWjziAn7ZGXAAAADHRlc3QtZWQyNTUxOQE=
        -----END OPENSSH PRIVATE KEY-----
        """

    static let ed25519Public = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBCANA5VCNzQu4TzG2vUtbWurU0J0TW5XnWjziAn7ZGX"

    /// RSA 2048bit
    static let rsa = """
        -----BEGIN OPENSSH PRIVATE KEY-----
        b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAABFwAAAAdzc2gtcn
        NhAAAAAwEAAQAAAQEAxZXi/4T0fb3R32cfQ7MApcfWqs8C/0KaR003nbtBHhbtsuHMF1OR
        3EmNJYgSufQhZ7JJw+cmW2Fz6YZVzwy+XLsbnmCHSQ9CFDISp+vpEJmiRuNB2fNyGd9G/g
        sIPKLU5qjpSaJNTvtPG5LVprO3XXUCytHy9OCEjlZ6hBtCzgb5aCGJtSQGQSVjKMSvFPln
        S7kZs6B3KMnu8VFByD1jcCltCbwcfwqfbQTiPnt0k10tqau/hnnGvnZqM/Y79AIPKDPrKU
        nJ5IxsBWPf2XqREduxFhyWkt22N3/RLnGxqOz3nWcmpW6BGBznpi7Fkaq0ycxIa6QyNOt5
        7tzg5wo0swAAA8AqKIuCKiiLggAAAAdzc2gtcnNhAAABAQDFleL/hPR9vdHfZx9DswClx9
        aqzwL/QppHTTedu0EeFu2y4cwXU5HcSY0liBK59CFnsknD5yZbYXPphlXPDL5cuxueYIdJ
        D0IUMhKn6+kQmaJG40HZ83IZ30b+Cwg8otTmqOlJok1O+08bktWms7dddQLK0fL04ISOVn
        qEG0LOBvloIYm1JAZBJWMoxK8U+WdLuRmzoHcoye7xUUHIPWNwKW0JvBx/Cp9tBOI+e3ST
        XS2pq7+Geca+dmoz9jv0Ag8oM+spScnkjGwFY9/ZepER27EWHJaS3bY3f9EucbGo7PedZy
        alboEYHOemLsWRqrTJzEhrpDI063nu3ODnCjSzAAAAAwEAAQAAAQB9LKL9vA5kZtBCFwOg
        kRO08zCVT8aXTmuNBmdYnxv24xG9xPzWPlRm2ZX5FAbBFd/f4PyIhrUvKUMUy80q+ejTuJ
        obsQ2kBG2Ze8uD5JnnsV00SZ8bY/aCW4iPQw/50jLM2m/I/XC6u813K4P9M1fUdl/JfE7O
        QjrYLgM6FEczW+zADdK7YzN50NKn+FvQ8mrztO7vezwMkkSIxkn1tmEGREEGMoFSvSl9eZ
        VXTsuO3URWlzCqMfVA6Naj9hvwkUwQrvpvWf0VX/Jf5k8ynHINdNHAWaFszZrrwsRWuwsL
        4GKbgPetmmlmHFUevp7+NZmkESF8pvce+cLsaaUY/kTpAAAAgQCJckEGFlFChGsH4ASiKg
        wG57ODP+QeCoLBm+SQXIDFnIRDnPtTWkhbiP5ImLHDy/PKyv22ARKiPedlcUpJszBBidCA
        r8sF/bx6um1l0/zDm/1yAjDShkUSRS+6OXp1lS4Z/WWUftCmglcGbMorjkoq7w+xsorqp5
        7V8Js6hGO2FAAAAIEA5Eu+d4JVK86DwwfG9aHS+QWR8N+HasUQwvpiKb2scS+ulGf1NQ8F
        EwGXs0HbUfOg5hutVsuH5f9T7Cl6Z775tiZ0Okz9Zlze9crCS8jbzT+P7tQPTIrgOPZlOX
        dRBB/nEiaM+2XIQbuMlC3ydHBL7bRKIetWUAttAW2ZGaae/ncAAACBAN2QF4KIZx0bUJwG
        EJMiIR9hleZ/+ExciDCG7RqeXA0TVO/QESGsLDglooA0PzC9XQvzQ7+qmGcIlPCC354g4y
        a/xIrrhoL3qV6HR+OpD4vtuoVZxpfJPXlZXL1BksWs0CoEUvtExDnSSKvYJzgPoJ4YcdtX
        PjeofJQT2ritg96lAAAACHRlc3QtcnNhAQI=
        -----END OPENSSH PRIVATE KEY-----
        """

    static let rsaPublic = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDFleL/hPR9vdHfZx9DswClx9aqzwL/QppHTTedu0EeFu2y4cwXU5HcSY0liBK59CFnsknD5yZbYXPphlXPDL5cuxueYIdJD0IUMhKn6+kQmaJG40HZ83IZ30b+Cwg8otTmqOlJok1O+08bktWms7dddQLK0fL04ISOVnqEG0LOBvloIYm1JAZBJWMoxK8U+WdLuRmzoHcoye7xUUHIPWNwKW0JvBx/Cp9tBOI+e3STXS2pq7+Geca+dmoz9jv0Ag8oM+spScnkjGwFY9/ZepER27EWHJaS3bY3f9EucbGo7PedZyalboEYHOemLsWRqrTJzEhrpDI063nu3ODnCjSz"

    /// パスフレーズ付きのEd25519
    static let encrypted = """
        -----BEGIN OPENSSH PRIVATE KEY-----
        b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jdHIAAAAGYmNyeXB0AAAAGAAAABCEhkX2PY
        y0rOaI2Dhzv1SRAAAAGAAAAAEAAAAzAAAAC3NzaC1lZDI1NTE5AAAAICuEgEjVnFo2xUPs
        WCdi32bvyZxBdCEEkPsALYHl2JGPAAAAoE22jcFWgBtcIHj80rZVLKN/GNk0E4nfBJ70Fl
        2GYq+osxdj99GWUmYxan3ngmW2UrUU0i1SftO017z5CUCkk8IAp7mlloUyuR59nsdXVirx
        is2F59YvwaDJB/gM9UVCWqMlQT4/g9aBPpD7MKCIU3kTEDj3HtAquBEAU3oAsdj02JosQj
        IEaT8L3CpdmrKfXBhbnXlVNXEhqYfn57RXspY=
        -----END OPENSSH PRIVATE KEY-----
        """

    /// ECDSA
    static let ecdsa = """
        -----BEGIN OPENSSH PRIVATE KEY-----
        b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAaAAAABNlY2RzYS
        1zaGEyLW5pc3RwMjU2AAAACG5pc3RwMjU2AAAAQQSx/3T8UeN2XvzSXB9ZLb/6HXXZ64P6
        Gsi7HcPqWpgNFpYVun/E2EF7VjxIRiwlfhejSmKanJb6zxlkQYWnASxaAAAAqMlwaNvJcG
        jbAAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBLH/dPxR43Ze/NJc
        H1ktv/odddnrg/oayLsdw+pamA0WlhW6f8TYQXtWPEhGLCV+F6NKYpqclvrPGWRBhacBLF
        oAAAAgQ5fUOlC+g2g6yv9O5Mr8WBhLdd8v6bzm6WmLPI1bz48AAAAKdGVzdC1lY2RzYQEC
        AwQFBg==
        -----END OPENSSH PRIVATE KEY-----
        """

    /// OpenSSH形式でないRSA (-m PEM)
    static let rsaPEM = """
        -----BEGIN RSA PRIVATE KEY-----
        MIIEogIBAAKCAQEAwru93GgxmA4RoWAt/qLoVCDyEQ6pOdkio8iss1R/hVf4SjhQ
        F/BFzYZ8JK90hS9W1ag3V9ixXCVCl3wdbZE51zDCZSxi8hAZQRy74UrMsJQ1PWAm
        0iHJ18wu4CzQVgKhv8KawWJhVSyDl2a6t33M8xCkVnNP6IXhfh9N65hiS1QfQHxb
        i8WnFagkH9cj66Zjc94PIE66gYxeD9GpS1pxdI77HgYB6KgyDudMbelQl1PJogWf
        HgFTa48JRRPIovCESffxj3mrlVJ5T7oQ+BaX6z+FYW+gi0j3eLbQzfzDD+NKz6+M
        1DPSV8gTbynLmuec2XDbwXTOfotxONAdsjzx0wIDAQABAoIBAGXTP+MphI1LBgMJ
        ROO6kZu0In+y1+BM3yUfgNbA33F9X3KH4bGyzP08TlvsdxRRfal5LX886vkQ7rJB
        jy3E26bfczbuL8r9igcXHFMhBslqpjAyv/nu+xlhRj2okUP4WlXoT33BkL216hVX
        /ViHaozK7fPaljUzFIcbnWYNJ5DVQSOod9Iivk+2fpva4k9eTvCTCzdBB5YUPCr7
        WkGIKZLi7J1LkK7NEFfn7GKmiYkVuWi2hpa4Ar24tmHw3XCIOdyYYYdToEDKoiH0
        nW56tNy2a32umZjxZOIolJ8kUoYGSAr6ant9bMyKdLHEyFBBC+2Nzn3vj0hCge5b
        lTMU/oECgYEA7GzcK6iqzYA1ya2oCfUwbb41oQUVYhTYDqPppLblPK7I/hwyv3Up
        z23n9p+cn7Gq9mP1lRyi+pN0kqGiNK8ZOcR9wpArl0PF3iPp7UCw0K0ZPpMSdHjW
        GlxeCFQrVpt19f9lBzax1HIAQW6vZ6EFT0WuhJMDG4yW1LigykYmixMCgYEA0ts0
        HEuj4cZ5zH4cQpOw81W9QkacFtHPDz/8B3Egq90k7qPcwxCQ+Ga98Bu3B4pio09G
        VL5z19lPZ5xcJnb2W299h4PhIMiLbSg4wh+jIR9VF2vSiyZsooCFKnVfp0IrFYfc
        78ENXPjyjHlaAZHIVbrzSwtJ2crGexJ1BvOAFkECgYAxPhM1fLHmj3ekg+jl+g2W
        LfHZkcd8YD8H/ZfiWL2yP+1ZD+J6AhstOwT/Vws2L7keDH/QCODhM+kpyUSRmI62
        e3h+F60cml8R/4Tvh3PMYuFJKTTE0Y42e1qSfYVxSnvtOr5+HCQ5zWzENBuQh/cl
        JaxNrJkPGd8oezPyLV5FxQKBgCQXpXnacLjq0lpwk8HJqhZc7MJ1d65oR3sixq83
        bBI/Dl1S6yzwnwAGBikddVzzESNHJJDI8OdXqUHg/90Nq+nG0cPqjRShf0w2AFEq
        PTAkPtp9eFKdRychvKmh4betmdZbpTPc5b6uVkY5V3DBVXtnPtHvorqG/SZ/6ExC
        TgCBAoGAU2e5I1EElyHe9huhzxqejzCXULBbMAPTOlzS7g9ittqj5IQUJ5J2n7oS
        p3I+WHiF/99nvh4KwIjbPAPIRGEHfvucjvhNJVAEk4tQ1WMJZvq3W5XMHCIYYVsd
        /LygyoFymRYBFAyNh9+bYkNg2uuXie+2Mu5WCGqqF/vm87AWmU8=
        -----END RSA PRIVATE KEY-----
        """

    /// コメントが「test ssh-ed25519」のRSA 1024bit
    static let rsaWithEd25519Comment = """
        -----BEGIN OPENSSH PRIVATE KEY-----
        b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAlwAAAAdzc2gtcn
        NhAAAAAwEAAQAAAIEAwcCbXg/1yjZ46TxYA0wTaai9E5zsEZg4DW0MWo+X9biyI8KBxmLr
        U0tTbNMIbs3VogQROgVuw/jBMressM0WH0un0PbBVx0IOSZnRxGpXafPVcpS88MgpUzIPY
        lRtzmdT2A4JPihoHzFb5HHTjLr3uHOnvU3g2muhkN2ZdokuVkAAAIIKHfWgyh31oMAAAAH
        c3NoLXJzYQAAAIEAwcCbXg/1yjZ46TxYA0wTaai9E5zsEZg4DW0MWo+X9biyI8KBxmLrU0
        tTbNMIbs3VogQROgVuw/jBMressM0WH0un0PbBVx0IOSZnRxGpXafPVcpS88MgpUzIPYlR
        tzmdT2A4JPihoHzFb5HHTjLr3uHOnvU3g2muhkN2ZdokuVkAAAADAQABAAAAgGzc4q8kOo
        8msiMic7VOjm3EkJAvkHiGVaA9kD5mBhTbdMQg6rfkJqMDZNl1bXyMjKder6sxGD5mS29K
        wm4InY93k+PfAOOH1vn+0APHC3RrwE9vZFXyEQd1rUTrEVWjCe5m0BDi6w9YZ/Dqi4DGhC
        s0zNnkLgEtaeZr3swKttkBAAAAQQDJnmIWhABE+dudlldrAKqPUoZ+kbG3Nc7QV+CIN0GF
        Wby1+aQY1kGpp2Q1mJPUYP2rDOsXILTxxE6IPi2lXFeIAAAAQQDmHHIrRcV7bQpSVE83cG
        CuovPVXlpazXKhAJBY2wghJdsa7LkOlLn5vdtolirEtDtemn1BIN9mIzn8hAoj0a85AAAA
        QQDXjPkeuQeDpxYQ9Ei7z+qsfFvzxnLHRyrBKOmYLKb8mvS0/Cs3qGz90uu0z0GokT2EcN
        OIcYKVuh10sMWjkzshAAAAEHRlc3Qgc3NoLWVkMjU1MTkBAg==
        -----END OPENSSH PRIVATE KEY-----
        """
}
